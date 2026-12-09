require 'spec_helper'
require 'rake'

RSpec.describe SpreeCrowdfunding::Finalizer do
  let(:campaign) { create(:campaign, :live, goal_amount: 60, currency: 'USD') }
  let(:variant) { create(:variant, price: 25) }
  let!(:tier) { create(:reward_tier, campaign: campaign, variant: variant, limit: 10) }

  def pledge_order(quantity: 1, shipping_cost: 5)
    complete_checkout!(build_checkout(variant, quantity: quantity, shipping_cost: shipping_cost))
  end

  def expire!
    campaign.update_columns(ends_at: 1.minute.ago)
  end

  describe 'goal met' do
    it 'funds the campaign when pledged equals the goal exactly, collecting pledges with no refunds' do
      pledge_order(quantity: 2) # 50
      pledge_order(quantity: 1) # 25 => 75 >= 60
      campaign.update_columns(goal_amount: 75)
      expire!

      expect_any_instance_of(Spree::Gateway::Bogus).not_to receive(:credit)
      expect(described_class.call(campaign)).to eq :funded

      campaign.reload
      expect(campaign.status).to eq 'funded'
      expect(campaign.finalized_at).to be_present
      expect(Spree::Pledge.pluck(:status).uniq).to eq ['collected']
      expect(Spree::Refund.count).to eq 0
    end

    it 'unlocks shipments once funded' do
      order = pledge_order(quantity: 3)
      expect(order.shipments.first.state).to eq 'pending'
      expire!
      described_class.call(campaign)
      expect(order.reload.shipments.first.state).to eq 'ready'
    end
  end

  describe 'goal missed (all or nothing)' do
    let!(:order) { pledge_order(quantity: 1, shipping_cost: 5) } # charged 30
    before { expire! }

    it 'fails the campaign and refunds each backer the charge minus the fee, then cancels and restocks' do
      stock_before = stock_for(variant)
      expect(described_class.call(campaign)).to eq :failed

      # fee = 30 * 2.9% + 0.30 = 1.17 -> refund 28.83
      refund = Spree::Refund.last
      expect(refund.amount).to eq BigDecimal('28.83')
      expect(order.payments.first.amount).to eq 30

      pledge = Spree::Pledge.find_by!(order_id: order.id)
      expect(pledge.status).to eq 'refunded'
      expect(pledge.refunded_amount).to eq BigDecimal('28.83')
      expect(order.reload.state).to eq 'canceled'
      expect(stock_for(variant)).to eq stock_before + 1
      expect(campaign.reload.status).to eq 'failed'
      expect(campaign.pledged_amount).to eq 0
      expect(campaign.backers_count).to eq 0
    end

    it 'uses the campaign fee settings, not constants' do
      campaign.update_columns(fee_percent: 10, fee_fixed: 0)
      described_class.call(campaign)
      expect(Spree::Refund.last.amount).to eq BigDecimal('27.00')
    end

    it 'never refunds a negative amount when the fee exceeds the charge' do
      campaign.update_columns(fee_fixed: 100)
      described_class.call(campaign)
      expect(Spree::Refund.count).to eq 0
      expect(Spree::Pledge.last.status).to eq 'refunded'
      expect(order.reload.state).to eq 'canceled'
    end

    it 'does not ask the gateway to cancel (and so refund in full) the payment a second time' do
      expect_any_instance_of(Spree::Gateway::Bogus).to receive(:credit).once.and_call_original
      expect_any_instance_of(Spree::Gateway::Bogus).not_to receive(:cancel)
      described_class.call(campaign)
      expect(Spree::Refund.sum(:amount)).to be < order.payments.first.amount
    end

    it 'is idempotent: a second call refunds nothing more and returns :already_final' do
      described_class.call(campaign)
      finalized_at = campaign.reload.finalized_at
      expect_any_instance_of(Spree::Gateway::Bogus).not_to receive(:credit)

      expect(described_class.call(campaign)).to eq :already_final
      expect(Spree::Refund.count).to eq 1
      expect(campaign.reload.finalized_at).to eq finalized_at
    end

    it 'is idempotent across two instances racing on a stale record' do
      stale = Spree::Campaign.find(campaign.id)
      described_class.call(campaign)
      expect(described_class.call(stale)).to eq :already_final
      expect(Spree::Refund.count).to eq 1
    end

    it 'does nothing before the deadline' do
      campaign.update_columns(ends_at: 1.day.from_now)
      expect(described_class.call(campaign)).to eq :not_due
      expect(campaign.reload.status).to eq 'live'
    end

    it 'with force: true resolves before the deadline (admin finalize now)' do
      campaign.update_columns(ends_at: 1.day.from_now)
      expect(described_class.call(campaign, force: true)).to eq :failed
    end
  end

  describe 'one failed refund' do
    it 'does not stop the others, logs the pledge id, and a retry completes only that one' do
      campaign.update_columns(goal_amount: 1000)
      first = pledge_order
      second = pledge_order
      third = pledge_order
      expire!

      calls = 0
      allow_any_instance_of(Spree::Gateway::Bogus).to receive(:credit) do
        calls += 1
        if calls == 2
          ActiveMerchant::Billing::Response.new(false, 'gateway down')
        else
          ActiveMerchant::Billing::Response.new(true, 'ok', {}, authorization: '12345')
        end
      end
      allow(Rails.logger).to receive(:error)

      expect(described_class.call(campaign)).to eq :failed
      statuses = [first, second, third].map { |o| Spree::Pledge.find_by!(order_id: o.id).status }
      expect(statuses).to eq %w[refunded pledged refunded]
      failed_id = Spree::Pledge.find_by!(order_id: second.id).id
      expect(Rails.logger).to have_received(:error).with(/refund failed for pledge #{failed_id}\b/)
      expect(campaign.reload.backers_count).to eq 1

      expect(described_class.call(campaign)).to eq :failed
      expect(Spree::Pledge.pluck(:status).uniq).to eq ['refunded']
      expect(Spree::Refund.count).to eq 3
      expect(described_class.call(campaign)).to eq :already_final
    end
  end

  describe 'edge cases' do
    it 'fails cleanly with zero pledges' do
      expire!
      expect(described_class.call(campaign)).to eq :failed
      expect(campaign.reload.status).to eq 'failed'
    end

    it 'keep_it_all below goal still funds, without refunds' do
      campaign.update_columns(funding_model: 'keep_it_all')
      pledge_order
      expire!
      expect_any_instance_of(Spree::Gateway::Bogus).not_to receive(:credit)
      expect(described_class.call(campaign)).to eq :funded
      expect(Spree::Pledge.last.status).to eq 'collected'
    end

    it 'keep_it_all with zero pledges fails' do
      campaign.update_columns(funding_model: 'keep_it_all')
      expire!
      expect(described_class.call(campaign)).to eq :failed
    end
  end

  describe '.cancel and Campaign#cancel!' do
    it 'refunds as a failed campaign does and marks the campaign canceled' do
      order = pledge_order
      expect(campaign.reload.cancel!.status).to eq 'canceled'
      expect(Spree::Pledge.find_by!(order_id: order.id).status).to eq 'refunded'
      expect(Spree::Refund.last.amount).to eq BigDecimal('28.83')
      expect(order.reload.state).to eq 'canceled'
      expect(described_class.cancel(campaign)).to eq :already_final
    end
  end

  describe 'rake crowdfunding:finalize_due' do
    before do
      Rake.application = Rake::Application.new
      Rake.application.rake_require('tasks/crowdfunding', [SpreeCrowdfunding::Engine.root.join('lib').to_s], [])
      Rake::Task.define_task(:environment)
    end

    it 'finalizes only due campaigns and is safe to run twice' do
      pledge_order
      expire!
      other = create(:campaign, :live, slug: 'later')
      task = Rake::Task['crowdfunding:finalize_due']

      expect { task.invoke }.to output(/#{campaign.slug}: failed/).to_stdout
      task.reenable
      expect { task.invoke }.to output(/0 campaign\(s\) due/).to_stdout

      expect(campaign.reload.status).to eq 'failed'
      expect(other.reload.status).to eq 'live'
      expect(Spree::Refund.count).to eq 1
    end
  end
end
