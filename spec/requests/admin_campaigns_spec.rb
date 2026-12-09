require 'spec_helper'

RSpec.describe 'Admin campaigns', type: :request do
  let(:admin) do
    Spree::LegacyUser.create!.tap { |user| user.spree_roles << Spree::Role.find_or_create_by!(name: 'admin') }
  end

  def sign_in(user)
    allow_any_instance_of(Spree::Admin::BaseController).to receive(:try_spree_current_user).and_return(user)
  end

  it 'answers a non-admin with 403' do
    sign_in(Spree::LegacyUser.create!)
    get '/admin/campaigns'
    follow_redirect!
    expect(response).to have_http_status(:forbidden)
  end

  it 'shows a Crowdfunding entry in the admin menu and renders the pages' do
    sign_in(admin)
    campaign = create(:campaign, name: 'Visible one')
    get '/admin/campaigns'
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Crowdfunding', 'Visible one', '/admin/campaigns')
    get "/admin/campaigns/#{campaign.id}/edit"
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Deadline', 'Terms and Conditions URL', 'Reward tiers')
    get "/admin/campaigns/#{campaign.id}"
    expect(response).to have_http_status(:ok)
    get '/admin/campaigns/new'
    expect(response).to have_http_status(:ok)
  end
end
