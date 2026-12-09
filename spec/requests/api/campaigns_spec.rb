require 'spec_helper'

RSpec.describe 'Public campaign API', type: :request do
  let(:base) { '/api/v2/storefront/crowdfunding/campaigns' }
  let!(:campaign) do
    create(:campaign, :live, slug: 'box', name: 'Box', goal_amount: 1000, currency: 'USD',
                             fine_print: 'Backers should read the terms.', terms_url: 'https://example.test/terms')
  end
  let(:variant) { stocked_variant(10, price: 25) }
  let!(:tier) { create(:reward_tier, campaign: campaign, variant: variant, title: 'Early', limit: 2, position: 1) }

  def early
    attrs['tiers'].find { |t| t['title'] == 'Early' }
  end

  def attrs
    JSON.parse(response.body).fetch('data').fetch('attributes')
  end

  it 'returns the documented fields, with no auth header' do
    get "#{base}/box"
    expect(response).to have_http_status(:ok)
    expect(attrs.keys).to match_array %w[
      slug name summary story status currency funding_model backers_count starts_at ends_at terms_url
      goal_amount pledged_amount percent_funded seconds_left open fine_print fees image_url tiers
    ]
    expect(attrs['goal_amount']).to eq '1000.0'
    expect(attrs['currency']).to eq 'USD'
    expect(attrs['status']).to eq 'live'
    expect(attrs['open']).to be true
    expect(attrs['seconds_left']).to be > 0
    expect(attrs['percent_funded']).to eq 0
  end

  it 'states the terms link, fine print and the refund-minus-fees rule' do
    get "#{base}/box"
    expect(attrs['terms_url']).to eq 'https://example.test/terms'
    expect(attrs['fine_print']).to include('Backers should read the terms.')
    expect(attrs['fine_print']).to include('refunded the amount charged minus payment processing fees (2.9% plus $0.30)')
    expect(attrs['fees']).to eq('percent' => '2.9', 'fixed' => '0.3', 'currency' => 'USD')
  end

  it 'follows edited fee settings' do
    other = create(:campaign, slug: 'other', fee_percent: 5, fee_fixed: 1)
    create(:reward_tier, campaign: other)
    other.update_columns(status: 'funded')
    get "#{base}/other"
    expect(attrs['fine_print']).to include('(5% plus $1.00)')
  end

  it 'reports percent_funded over 100 when overfunded' do
    campaign.update_columns(pledged_amount: 1500)
    get "#{base}/box"
    expect(attrs['percent_funded']).to eq 150
    expect(attrs['pledged_amount']).to eq '1500.0'
  end

  it 'tracks tier remaining and sold_out from stock' do
    get "#{base}/box"
    t = early
    expect(t).to include('title' => 'Early', 'price' => '25.0', 'limit' => 2, 'remaining' => 2, 'sold_out' => false, 'claimed' => 0)
    expect(t.keys).to match_array %w[id variant_id title description price limit claimed remaining sold_out]

    variant.stock_items.first.set_count_on_hand(0)
    get "#{base}/box"
    expect(early).to include('remaining' => 0, 'sold_out' => true)
  end

  it 'counts claimed units from live pledges' do
    complete_checkout!(build_checkout(variant))
    get "#{base}/box"
    expect(early).to include('claimed' => 1, 'remaining' => 1)
    expect(attrs['backers_count']).to eq 1
    expect(attrs['pledged_amount']).to eq '25.0'
  end

  it 'exposes no order, email or backer identity anywhere' do
    order = complete_checkout!(build_checkout(variant))
    get "#{base}/box"
    body = response.body
    expect(body).not_to include(order.number)
    expect(body).not_to include('backer@example.test')
    expect(body).not_to match(/email|order_id|display_name|pledges/)
  end

  it 'returns 404 for draft, canceled and unknown campaigns' do
    create(:campaign, slug: 'drafty')
    create(:campaign, slug: 'gone').update_columns(status: 'canceled')
    %w[drafty gone nope].each do |slug|
      get "#{base}/#{slug}"
      expect(response).to have_http_status(:not_found)
    end
    get base
    slugs = JSON.parse(response.body)['data'].map { |d| d['attributes']['slug'] }
    expect(slugs).to eq ['box']
  end

  it 'still returns a live campaign that has not started, with starts_at set' do
    campaign.update_columns(starts_at: 3.days.from_now)
    get "#{base}/box"
    expect(response).to have_http_status(:ok)
    expect(attrs['open']).to be false
    expect(attrs['starts_at']).to be_present
  end

  it 'lists funded campaigns and is cacheable for 15 seconds' do
    campaign.update_columns(status: 'funded')
    get base
    expect(response.headers['Cache-Control']).to include('max-age=15')
    expect(response.headers['Cache-Control']).to include('public')
    expect(JSON.parse(response.body)['data'].size).to eq 1
  end

  it 'never finalizes or changes a campaign past its deadline on read' do
    campaign.update_columns(ends_at: 1.hour.ago)
    get "#{base}/box"
    expect(attrs['status']).to eq 'live'
    expect(attrs['seconds_left']).to eq 0
    expect(attrs['open']).to be false
    expect(campaign.reload.status).to eq 'live'
    expect(campaign.finalized_at).to be_nil
  end

  it 'returns an image url when an image is attached' do
    campaign.image.attach(io: StringIO.new('x'), filename: 'a.png', content_type: 'image/png')
    get "#{base}/box"
    expect(attrs['image_url']).to match(%r{\Ahttp://.+/rails/active_storage/blobs/})
  end
end
