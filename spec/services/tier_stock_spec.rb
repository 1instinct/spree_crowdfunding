require 'spec_helper'

RSpec.describe SpreeCrowdfunding::TierStock do
  let(:variant) { create(:variant) }

  it 'sets non-backorderable stock equal to the limit' do
    create(:reward_tier, variant: variant, limit: 3)
    item = variant.stock_items.first.reload
    expect(item.count_on_hand).to eq 3
    expect(item.backorderable).to be false
  end

  it 'makes an uncapped tier backorderable' do
    create(:reward_tier, variant: variant, limit: nil)
    expect(variant.stock_items.first.reload.backorderable).to be true
  end

  it 'follows a changed limit' do
    tier = create(:reward_tier, variant: variant, limit: 3)
    tier.update!(limit: 10)
    expect(variant.stock_items.sum(:count_on_hand)).to eq 10
  end
end
