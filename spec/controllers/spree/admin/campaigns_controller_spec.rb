require 'spec_helper'

RSpec.describe Spree::Admin::CampaignsController, type: :controller do
  routes { Spree::Core::Engine.routes }
  render_views

  let(:admin) do
    Spree::LegacyUser.create!.tap { |user| user.spree_roles << Spree::Role.find_or_create_by!(name: 'admin') }
  end
  let(:plain_user) { Spree::LegacyUser.create! }

  def spree
    Spree::Core::Engine.routes.url_helpers
  end

  def sign_in(user)
    allow(controller).to receive(:try_spree_current_user).and_return(user)
  end

  context 'as a non-admin user' do
    before { sign_in(plain_user) }

    it 'is sent to the forbidden page' do
      get :index
      expect(response).to redirect_to(spree.admin_forbidden_path)
    end

    it 'cannot launch, finalize or cancel' do
      campaign = create(:campaign)
      %i[launch finalize cancel].each do |action|
        post action, params: { id: campaign.id }
        expect(response).to redirect_to(spree.admin_forbidden_path)
      end
      expect(campaign.reload.status).to eq 'draft'
    end
  end

  context 'as an admin' do
    before { sign_in(admin) }

    describe 'GET index' do
      it 'lists campaigns with status, progress and backers' do
        create(:campaign, name: 'Spring drive', goal_amount: 200, pledged_amount: 50, backers_count: 3)
        get :index
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Spring drive', 'draft', '$50.00', '$200.00', '25%')
      end
    end

    describe 'POST create' do
      let(:params) do
        { campaign: {
          name: 'Drive', slug: 'drive', goal_amount: '2500', currency: 'EUR', ends_at: 40.days.from_now.strftime('%Y-%m-%dT%H:%M'),
          fee_percent: '3.5', fee_fixed: '0.25', terms_url: 'https://example.test/t', fine_print: 'Read this.',
          reward_tiers_attributes: {
            '0' => { title: 'Basic', new_price: '20', limit: '5', position: '0' },
            '1' => { title: 'Plus', new_price: '45', position: '1' },
            '2' => { title: '', new_price: '', position: '2' }
          }
        } }
      end

      it 'saves goal, currency, deadline, fees, terms and fine print from the form, never hardcoded' do
        post :create, params: params
        campaign = Spree::Campaign.find_by!(slug: 'drive')
        expect(campaign.goal_amount).to eq 2500
        expect(campaign.currency).to eq 'EUR'
        expect(campaign.fee_percent).to eq BigDecimal('3.5')
        expect(campaign.fee_fixed).to eq BigDecimal('0.25')
        expect(campaign.ends_at).to be > 39.days.from_now
        expect(campaign.terms_url).to eq 'https://example.test/t'
        expect(campaign.fine_print).to eq 'Read this.'
        expect(response).to redirect_to(spree.admin_campaign_path(campaign))
      end

      it 'creates ordinary products for new tiers, flags their variants and sets stock from the limit' do
        post :create, params: params
        tiers = Spree::Campaign.find_by!(slug: 'drive').reward_tiers.to_a
        expect(tiers.map(&:title)).to eq %w[Basic Plus]
        basic = tiers.first
        expect(basic.variant.product).to be_a(Spree::Product)
        expect(basic.variant.crowdfunding_reward).to be true
        expect(basic.price).to eq 20
        expect(basic.variant.stock_items.sum(:count_on_hand)).to eq 5
        expect(tiers.last.limit).to be_nil
      end

      it 're-renders with errors for an invalid goal' do
        params[:campaign][:goal_amount] = '0'
        post :create, params: params
        expect(response).to have_http_status(:ok)
        expect(Spree::Campaign.count).to eq 0
      end
    end

    describe 'PATCH update' do
      let(:campaign) { create(:campaign, :live) }

      it 'lets goal and deadline change while live' do
        patch :update, params: { id: campaign.id, campaign: { goal_amount: '9000', ends_at: 90.days.from_now.strftime('%Y-%m-%dT%H:%M') } }
        expect(campaign.reload.goal_amount).to eq 9000
        expect(campaign.ends_at).to be > 89.days.from_now
      end

      it 'ignores fee, currency and funding model changes while live' do
        patch :update, params: { id: campaign.id, campaign: { fee_percent: '9', fee_fixed: '9', currency: 'EUR', funding_model: 'keep_it_all' } }
        campaign.reload
        expect([campaign.fee_percent, campaign.fee_fixed, campaign.currency, campaign.funding_model])
          .to eq [BigDecimal('2.9'), BigDecimal('0.3'), 'USD', 'all_or_nothing']
      end

      it 'blocks editing tier price and limit once live' do
        tier = campaign.reward_tiers.first
        patch :update, params: { id: campaign.id, campaign: { reward_tiers_attributes: { '0' => { id: tier.id, limit: '500' } } } }
        expect(tier.reload.limit).to be_nil
        expect(response).to have_http_status(:ok)
      end

      it 'renders the edit form with fee fields disabled once launched' do
        get :edit, params: { id: campaign.id }
        page = Nokogiri::HTML(response.body)
        %w[fee_percent fee_fixed currency funding_model].each do |field|
          expect(page.at_css("[name='campaign[#{field}]']")['disabled']).to be_present
        end
        expect(page.at_css("[name='campaign[goal_amount]']")['disabled']).to be_nil
      end
    end

    describe 'member actions' do
      before { create(:payment_method) }

      it 'launch moves a valid draft to live' do
        campaign = create(:campaign)
        create(:reward_tier, campaign: campaign)
        post :launch, params: { id: campaign.id }
        expect(campaign.reload.status).to eq 'live'
        expect(flash[:success]).to be_present
      end

      it 'launch fails with a flash when invalid' do
        campaign = create(:campaign)
        post :launch, params: { id: campaign.id }
        expect(campaign.reload.status).to eq 'draft'
        expect(flash[:error]).to include('tier')
      end

      it 'finalize calls the Finalizer with force' do
        campaign = create(:campaign, :live)
        expect(SpreeCrowdfunding::Finalizer).to receive(:call).with(campaign, force: true).and_return(:failed)
        post :finalize, params: { id: campaign.id }
        expect(flash[:success]).to include('failed')
      end

      it 'cancel calls cancel!' do
        campaign = create(:campaign, :live)
        expect_any_instance_of(Spree::Campaign).to receive(:cancel!)
        post :cancel, params: { id: campaign.id }
        expect(response).to redirect_to(spree.admin_campaign_path(campaign))
      end

      it 'finalize on a finished campaign reports it' do
        campaign = create(:campaign)
        campaign.update_columns(status: 'failed')
        post :finalize, params: { id: campaign.id }
        expect(flash[:error]).to include('already')
      end
    end

    describe 'GET show' do
      it 'lists tiers and pledges' do
        campaign = create(:campaign, :live)
        order = complete_checkout!(build_checkout(create(:reward_tier, campaign: campaign, limit: 3, variant: create(:variant)).variant))
        get :show, params: { id: campaign.id }
        expect(response.body).to include(order.number, 'pledged', 'Tiers')
      end
    end

    describe 'GET pledges (CSV)' do
      it 'lists only pledged and collected pledges with order, email, amount, status and address' do
        campaign = create(:campaign, :live)
        variant = create(:reward_tier, campaign: campaign, limit: 5, variant: create(:variant)).variant
        good = complete_checkout!(build_checkout(variant))
        bad = complete_checkout!(build_checkout(variant))
        Spree::Pledge.find_by!(order_id: bad.id).update_columns(status: 'canceled')
        good.ship_address.update_columns(address1: '=cmd|calc')

        get :pledges, params: { id: campaign.id, format: :csv }
        expect(response.content_type).to include('text/csv')
        rows = CSV.parse(response.body, headers: true)
        expect(rows.map { |r| r['Order'] }).to eq [good.number]
        row = rows.first
        expect(row['Email']).to eq 'backer@example.test'
        expect(row['Status']).to eq 'pledged'
        expect(row['Address 1']).to eq "'=cmd|calc"
        expect(rows.headers).to include('Ship to name', 'City', 'Postal code', 'Country')
      end
    end

    describe 'DELETE destroy' do
      it 'removes a draft campaign' do
        campaign = create(:campaign)
        delete :destroy, params: { id: campaign.id }
        expect(Spree::Campaign.exists?(campaign.id)).to be false
      end
    end
  end
end
