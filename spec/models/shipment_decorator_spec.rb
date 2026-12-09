require 'spec_helper'

RSpec.describe 'Shipment holding for a live campaign' do
  let(:campaign) { create(:campaign, :live) }
  let(:variant) { create(:variant) }
  let!(:tier) { create(:reward_tier, campaign: campaign, variant: variant, limit: 5) }

  it 'keeps the shipment pending while the campaign is live, though the order is paid' do
    order = complete_checkout!(build_checkout(variant))
    expect(order.payment_state).to eq 'paid'
    shipment = order.shipments.first
    expect(shipment.state).to eq 'pending'
    expect(shipment.determine_state(order)).to eq 'pending'
  end

  it 'can become ready once the campaign is no longer live' do
    order = complete_checkout!(build_checkout(variant))
    campaign.update_columns(status: 'funded')
    shipment = order.shipments.first
    expect(shipment.determine_state(order)).to eq 'ready'
    shipment.update!(order)
    expect(shipment.reload.state).to eq 'ready'
  end

  it 'does not touch shipments of ordinary orders' do
    plain = stocked_variant
    order = complete_checkout!(build_checkout(plain, payment_method: capturing_payment_method))
    expect(order.shipments.first.state).to eq 'ready'
  end
end
