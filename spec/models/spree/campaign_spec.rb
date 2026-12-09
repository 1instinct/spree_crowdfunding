require 'spec_helper'

RSpec.describe Spree::Campaign do
  let(:campaign) { create(:campaign) }

  it 'has a valid factory' do
    expect(campaign).to be_valid
  end

  describe 'validations' do
    it 'requires a unique, URL-safe slug' do
      create(:campaign, slug: 'one')
      expect(build(:campaign, slug: 'one')).not_to be_valid
      expect(build(:campaign, slug: 'Not Safe!')).not_to be_valid
      expect(build(:campaign, slug: 'fine-slug-2')).to be_valid
    end

    it 'requires a goal above zero, set per campaign' do
      expect(build(:campaign, goal_amount: 0)).not_to be_valid
      expect(build(:campaign, goal_amount: nil)).not_to be_valid
      expect(build(:campaign, goal_amount: 2500.5, currency: 'EUR')).to be_valid
    end

    it 'requires ends_at after starts_at' do
      expect(build(:campaign, starts_at: 2.days.from_now, ends_at: 1.day.from_now)).not_to be_valid
      expect(build(:campaign, starts_at: 1.day.from_now, ends_at: 2.days.from_now)).to be_valid
    end

    it 'allows a draft without a deadline' do
      expect(build(:campaign, ends_at: nil)).to be_valid
    end

    it 'only accepts an http(s) terms_url' do
      expect(build(:campaign, terms_url: 'javascript:alert(1)')).not_to be_valid
      expect(build(:campaign, terms_url: 'https://example.test/t')).to be_valid
      expect(build(:campaign, terms_url: nil)).to be_valid
    end

    it 'defaults fees to the standard card rate' do
      c = Spree::Campaign.new
      expect([c.fee_percent, c.fee_fixed]).to eq [BigDecimal('2.9'), BigDecimal('0.3')]
    end
  end

  describe 'fees' do
    it 'computes the fee as percent plus fixed, rounded half up' do
      expect(campaign.fee_for(100)).to eq BigDecimal('3.20')
      expect(campaign.fee_for(BigDecimal('25.50'))).to eq BigDecimal('1.04')
    end

    it 'refunds the charge minus the fee' do
      expect(campaign.refund_for(100)).to eq BigDecimal('96.80')
    end

    it 'never refunds a negative amount' do
      expect(campaign.refund_for(BigDecimal('0.20'))).to eq 0
    end

    it 'follows configured settings' do
      c = build(:campaign, fee_percent: 5, fee_fixed: 0)
      expect(c.refund_for(200)).to eq 190
    end

    it 'states the rule from the live settings in the fine print text' do
      c = build(:campaign, fee_percent: 2.9, fee_fixed: 0.3, fine_print: 'Custom text.')
      expect(c.fine_print_text).to start_with('Custom text.')
      expect(c.fine_print_text).to include('refunded the amount charged minus payment processing fees (2.9% plus $0.30)')
    end

    it 'omits the refund rule for keep_it_all' do
      c = build(:campaign, funding_model: 'keep_it_all', fine_print: 'Only this.')
      expect(c.fine_print_text).to eq 'Only this.'
    end
  end

  describe '#launch!' do
    before { create(:payment_method) }

    it 'goes live with a tier, a future deadline, terms and a payment method' do
      create(:reward_tier, campaign: campaign)
      expect(campaign.reload.launch!.status).to eq 'live'
    end

    it 'fails without tiers' do
      expect { campaign.launch! }.to raise_error(ActiveRecord::RecordInvalid)
      expect(campaign.reload.status).to eq 'draft'
    end

    it 'fails when a tier product is not available' do
      tier = create(:reward_tier, campaign: campaign, title: 'Hidden one')
      tier.variant.product.update_columns(available_on: nil)
      expect { campaign.reload.launch! }.to raise_error(ActiveRecord::RecordInvalid, /available product.*Hidden one/)
    end

    it 'fails without a future ends_at' do
      create(:reward_tier, campaign: campaign)
      campaign.update_columns(ends_at: 1.hour.ago)
      expect { campaign.reload.launch! }.to raise_error(ActiveRecord::RecordInvalid, /Ends at/)
    end

    it 'fails without terms_url' do
      create(:reward_tier, campaign: campaign)
      campaign.update_columns(terms_url: nil)
      expect { campaign.reload.launch! }.to raise_error(ActiveRecord::RecordInvalid, /Terms url/)
    end

    it 'fails from a non-draft status' do
      create(:reward_tier, campaign: campaign)
      campaign.reload.launch!
      expect { campaign.launch! }.to raise_error(ActiveRecord::RecordInvalid, /draft/)
    end

    it 'fails without an active payment method' do
      Spree::PaymentMethod.update_all(active: false)
      create(:reward_tier, campaign: campaign)
      expect { campaign.reload.launch! }.to raise_error(ActiveRecord::RecordInvalid, /payment method/)
    end
  end

  describe 'locking once live' do
    let(:live) { create(:campaign, :live) }

    it 'rejects changes to fees, currency and funding model' do
      expect(live.update(fee_percent: 1)).to be false
      expect(live.errors[:fee_percent]).to be_present
      expect(live.reload.update(currency: 'EUR')).to be false
      expect(live.reload.update(funding_model: 'keep_it_all')).to be false
    end

    it 'still allows editing goal and a future deadline' do
      expect(live.update(goal_amount: 5000, ends_at: 60.days.from_now)).to be true
    end

    it 'rejects moving the deadline into the past' do
      expect(live.update(ends_at: 1.day.ago)).to be false
    end
  end

  describe 'progress' do
    it 'percent_funded is an integer and exceeds 100 when overfunded' do
      campaign.update!(goal_amount: 1000, pledged_amount: 1500)
      expect(campaign.percent_funded).to eq 150
      expect(campaign.percent_funded).to be_a(Integer)
    end

    it 'seconds_left never goes negative' do
      campaign.update_columns(ends_at: 1.day.ago)
      expect(campaign.seconds_left).to eq 0
      campaign.update_columns(ends_at: 90.seconds.from_now)
      expect(campaign.seconds_left).to be_between(88, 90)
    end

    it 'open? needs live status and the window' do
      live = create(:campaign, :live)
      expect(live).to be_open
      live.update_columns(starts_at: 1.hour.from_now)
      expect(live).not_to be_open
      expect(campaign).not_to be_open
    end
  end

  describe '#recount!' do
    it 'rebuilds counters from pledged and collected pledges only' do
      create(:order).tap { |o| Spree::Pledge.create!(campaign: campaign, order: o, amount: 40, status: 'pledged') }
      create(:order).tap { |o| Spree::Pledge.create!(campaign: campaign, order: o, amount: 60, status: 'collected') }
      create(:order).tap { |o| Spree::Pledge.create!(campaign: campaign, order: o, amount: 99, status: 'canceled') }
      create(:order).tap { |o| Spree::Pledge.create!(campaign: campaign, order: o, amount: 98, status: 'payment_failed') }
      create(:order).tap { |o| Spree::Pledge.create!(campaign: campaign, order: o, amount: 97, status: 'refunded') }
      campaign.update_columns(pledged_amount: 12345, backers_count: 77)
      campaign.recount!
      expect(campaign.reload.pledged_amount).to eq 100
      expect(campaign.backers_count).to eq 2
    end
  end

  describe '#cancel!' do
    it 'closes a draft' do
      expect(campaign.cancel!.status).to eq 'canceled'
    end
  end
end
