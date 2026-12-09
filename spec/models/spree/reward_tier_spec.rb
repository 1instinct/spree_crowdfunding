require 'spec_helper'

RSpec.describe Spree::RewardTier do
  let(:campaign) { create(:campaign) }
  let(:variant) { create(:variant, price: 25) }

  it 'flags its variant and links the campaign' do
    create(:reward_tier, campaign: campaign, variant: variant)
    variant.reload
    expect(variant.crowdfunding_reward).to be true
    expect(variant.crowdfunding_campaign_id).to eq campaign.id
  end

  it 'unflags the variant when destroyed' do
    tier = create(:reward_tier, campaign: campaign, variant: variant)
    tier.destroy
    expect(variant.reload.crowdfunding_reward).to be false
    expect(variant.crowdfunding_campaign_id).to be_nil
  end

  it 'allows a variant in only one tier' do
    create(:reward_tier, campaign: campaign, variant: variant)
    expect(build(:reward_tier, campaign: create(:campaign), variant: variant)).not_to be_valid
  end

  it 'reads its price from the variant, not a copy' do
    tier = create(:reward_tier, campaign: campaign, variant: variant)
    expect(tier.price).to eq 25
    variant.default_price.update!(amount: 30)
    expect(tier.reload.price).to eq 30
  end

  it 'has no cap and no remaining count when limit is nil' do
    tier = create(:reward_tier, campaign: campaign, variant: variant, limit: nil)
    expect(tier.remaining).to be_nil
    expect(tier).not_to be_sold_out
  end

  it 'takes its remaining count from Spree stock and is sold out at zero' do
    tier = create(:reward_tier, campaign: campaign, variant: variant, limit: 2)
    expect(tier.remaining).to eq 2
    variant.stock_items.first.set_count_on_hand(0)
    expect(tier.reload).to be_sold_out
  end

  it 'rejects a negative limit' do
    expect(build(:reward_tier, campaign: campaign, limit: -1)).not_to be_valid
  end

  it 'leaves ordinary variants unflagged' do
    expect(create(:variant).crowdfunding_reward).to be false
  end
end
