require 'spec_helper'

RSpec.describe SpreeCrowdfunding::PledgeRecorder do
  let(:campaign) { create(:campaign, :live) }
  let(:variant) { create(:variant, price: 25) }
  let!(:tier) { create(:reward_tier, campaign: campaign, variant: variant, limit: 5) }

  def pledge_order(quantity: 1)
    complete_checkout!(build_checkout(variant, quantity: quantity))
  end

  describe 'completing a tier order' do
    it 'creates one pledge for the item total and captures an authorized payment' do
      order = pledge_order(quantity: 2)

      pledge = Spree::Pledge.find_by!(order_id: order.id)
      expect(pledge.status).to eq 'pledged'
      expect(pledge.amount).to eq order.item_total
      expect(pledge.amount).to eq 50
      expect(order.payments.pluck(:state)).to eq ['completed']
      expect(order.reload.payment_state).to eq 'paid'
      expect(campaign.reload.pledged_amount).to eq 50
      expect(campaign.backers_count).to eq 1
    end

    it 'excludes shipping and tax from the pledge amount' do
      order = complete_checkout!(build_checkout(variant, shipping_cost: 5))
      expect(order.total).to eq order.item_total + 5
      expect(Spree::Pledge.find_by!(order_id: order.id).amount).to eq order.item_total
    end

    it 'is idempotent: running the recorder again keeps one pledge and the same counters' do
      order = pledge_order
      expect { 2.times { described_class.call(order.reload) } }.not_to change(Spree::Pledge, :count)
      expect(campaign.reload.backers_count).to eq 1
      expect(campaign.pledged_amount).to eq 25
    end

    it 'does nothing for an order without tiers' do
      plain = stocked_variant
      order = complete_checkout!(build_checkout(plain))
      expect(Spree::Pledge.where(order_id: order.id)).to be_empty
      expect(described_class.call(order)).to be_nil
    end
  end

  describe 'when capture fails' do
    before do
      allow_any_instance_of(Spree::Gateway::Bogus).to receive(:capture)
        .and_return(ActiveMerchant::Billing::Response.new(false, 'declined'))
    end

    it 'marks the pledge payment_failed, cancels the order, restocks and does not count it' do
      before_stock = stock_for(variant)
      order = pledge_order

      expect(Spree::Pledge.find_by!(order_id: order.id).status).to eq 'payment_failed'
      expect(order.reload.state).to eq 'canceled'
      expect(stock_for(variant)).to eq before_stock
      expect(campaign.reload.pledged_amount).to eq 0
      expect(campaign.backers_count).to eq 0
    end
  end

  describe 'when two backers take the last unit' do
    before do
      tier.update_columns(limit: 1)
      SpreeCrowdfunding::TierStock.sync(tier.reload)
    end

    it 'refuses the second completion with Spree stock error, leaving one pledge and no negative stock' do
      first = build_checkout(variant)
      second = build_checkout(variant)
      complete_checkout!(first)

      expect(try_complete(second)).to be false
      expect(second.reload.state).not_to eq 'complete'
      expect(second.errors.full_messages.to_sentence).to match(/insufficient quantity/i)
      expect(stock_for(variant)).to eq 0
      expect(Spree::StockItem.where(variant_id: variant.id).where('count_on_hand < 0')).to be_empty
      expect(Spree::Pledge.count).to eq 1
      expect(campaign.reload.backers_count).to eq 1
    end

    it 'rolls the step back when the stock write itself fails mid-transition' do
      first = build_checkout(variant)
      second = build_checkout(variant)
      allow_any_instance_of(Spree::Order).to receive(:ensure_line_items_are_in_stock).and_return(true)

      complete_checkout!(first)
      expect(try_complete(second)).to be false
      expect(second.reload.state).not_to eq 'complete'
      expect(stock_for(variant)).to eq 0
      expect(Spree::Pledge.count).to eq 1
    end
  end

  describe 'checkout after the campaign closes' do
    it 'refuses to complete an order whose campaign is no longer open' do
      order = build_checkout(variant)
      campaign.update_columns(ends_at: 1.minute.ago)
      expect(try_complete(order)).to be false
      expect(order.reload.state).not_to eq 'complete'
      expect(Spree::Pledge.count).to eq 0
    end
  end

  describe 'order cancel' do
    it 'marks the pledge canceled, restocks and decrements counters' do
      order = pledge_order
      order.cancel!

      expect(Spree::Pledge.find_by!(order_id: order.id).status).to eq 'canceled'
      expect(stock_for(variant)).to eq 5
      expect(campaign.reload.pledged_amount).to eq 0
      expect(campaign.backers_count).to eq 0
    end
  end
end
