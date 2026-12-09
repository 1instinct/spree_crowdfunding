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

RSpec.describe Spree::RewardTier, 'creating a product' do
  let(:campaign) { create(:campaign) }

  it 'creates an ordinary product and flags only its master variant' do
    tier = Spree::RewardTier.create!(campaign: campaign, title: 'Standard box', new_price: 40, limit: 3)
    product = tier.variant.product
    expect(product.name).to eq 'Standard box'
    expect(tier.price).to eq 40
    expect(tier.variant).to be_is_master
    expect(tier.variant.crowdfunding_reward).to be true
    expect(product.class).to eq Spree::Product
  end

  it 'prices in the campaign currency' do
    eur = create(:campaign, currency: 'EUR')
    tier = Spree::RewardTier.create!(campaign: eur, title: 'Euro tier', new_price: 30)
    expect(tier.reload.price).to eq 30
    expect(tier.variant.price_in('EUR').amount).to eq 30
  end

  it 'links an existing variant instead when one is given' do
    variant = create(:variant)
    tier = Spree::RewardTier.create!(campaign: campaign, title: 'Existing', variant: variant)
    expect(tier.variant).to eq variant
  end

  context 'once the campaign is live' do
    let(:live) { create(:campaign, :live) }
    let(:tier) { live.reward_tiers.first }

    it 'locks the limit and the variant' do
      expect(tier.update(limit: 99)).to be false
      expect(tier.errors[:limit]).to be_present
    end

    it 'still allows editing the description' do
      expect(tier.update(description: 'Better words')).to be true
    end

    it 'locks the variant price' do
      price = tier.variant.default_price
      expect(price.update(amount: 1)).to be false
      expect(price.errors[:amount]).to be_present
    end

    it 'blocks adding or removing tiers through the campaign' do
      live.reward_tiers.build(title: 'Late', new_price: 5)
      expect(live.save).to be false
      expect(live.errors[:reward_tiers]).to be_present
    end
  end

  it 'leaves prices of ordinary variants editable' do
    variant = create(:variant)
    expect(variant.default_price.update(amount: 77)).to be true
  end
end
