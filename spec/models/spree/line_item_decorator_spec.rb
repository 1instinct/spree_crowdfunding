require 'spec_helper'

RSpec.describe 'Cart rules for reward tiers' do
  let(:campaign) { create(:campaign, :live) }
  let(:tier) { create(:reward_tier, campaign: campaign, limit: 5, variant: create(:variant, price: 25)) }
  let(:order) { create(:order, user: nil, email: 'b@example.test') }

  before { campaign && tier }

  def add(variant, quantity = 1)
    Spree::Cart::AddItem.call(order: order, variant: variant, quantity: quantity)
  end

  def messages(result)
    Array(result.error.value).to_sentence
  end

  it 'accepts a tier of a live, open campaign' do
    expect(add(tier.variant)).to be_success
    expect(order.reload.line_items.count).to eq 1
  end

  it 'rejects a tier of a draft campaign' do
    other = create(:campaign)
    draft_tier = create(:reward_tier, campaign: other, variant: create(:variant))
    result = add(draft_tier.variant)
    expect(result).to be_failure
    expect(messages(result)).to match(/not accepting pledges/)
    expect(order.reload.line_items).to be_empty
  end

  it 'rejects a tier before the campaign starts' do
    campaign.update_columns(starts_at: 1.day.from_now)
    result = add(tier.variant)
    expect(result).to be_failure
    expect(messages(result)).to match(/not accepting pledges/)
  end

  it 'rejects a tier after ends_at' do
    campaign.update_columns(ends_at: 1.minute.ago)
    result = add(tier.variant)
    expect(result).to be_failure
    expect(messages(result)).to match(/not accepting pledges/)
  end

  it 'rejects a tier once the campaign is finalized' do
    campaign.update_columns(status: 'failed', finalized_at: Time.current)
    result = add(tier.variant)
    expect(result).to be_failure
    expect(messages(result)).to match(/not accepting pledges/)
  end

  it 'rejects a tier from another campaign in the same order and leaves the order unchanged' do
    add(tier.variant)
    other = create(:campaign, :live)
    other_tier = create(:reward_tier, campaign: other, variant: create(:variant))
    result = add(other_tier.variant)
    expect(result).to be_failure
    expect(messages(result)).to match(/one campaign/)
    expect(order.reload.line_items.map(&:variant)).to eq [tier.variant]
  end

  it 'rejects an ordinary product in an order that holds a tier' do
    add(tier.variant)
    result = add(create(:variant))
    expect(result).to be_failure
    expect(messages(result)).to match(/separate order/)
    expect(order.reload.line_items.count).to eq 1
  end

  it 'rejects a tier in an order that holds an ordinary product' do
    add(create(:variant))
    result = add(tier.variant)
    expect(result).to be_failure
    expect(messages(result)).to match(/separate order/)
  end

  it 'rejects a sold-out tier through Spree stock' do
    tier.variant.stock_items.first.set_count_on_hand(0)
    result = add(tier.variant)
    expect(result).to be_failure
    
  end

  it 'rejects more than the remaining stock' do
    result = add(tier.variant, 6)
    expect(result).to be_failure
    
  end

  context 'with ordinary products only' do
    it 'is unaffected: several non-flagged variants sit in one order' do
      a = create(:variant)
      b = create(:variant)
      add(a)
      add(b)
      expect(order.reload.line_items.map(&:variant)).to match_array [a, b]
    end

    it 'is unaffected when a draft campaign exists' do
      expect(create(:variant).crowdfunding_reward).to be false
      expect(add(create(:variant))).to be_success
    end
  end
end
