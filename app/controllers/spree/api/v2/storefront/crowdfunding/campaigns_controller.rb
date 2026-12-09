module Spree
  module Api
    module V2
      module Storefront
        module Crowdfunding
          # Public, unauthenticated progress for campaigns. Read-only: it never finalizes or
          # changes anything. The superclass is spelled out in full so hosts on the classic
          # autoloader cannot resolve a bare BaseController to a different class.
          class CampaignsController < ::Spree::Api::V2::BaseController
            def index
              campaigns = Spree::Campaign.public_visible.order(created_at: :desc)
              render_campaigns(campaigns.to_a)
            end

            def show
              campaign = Spree::Campaign.public_visible.find_by(slug: params[:slug])
              return render_error_payload('Campaign not found', 404) if campaign.nil?

              render_campaigns(campaign)
            end

            private

            def render_campaigns(resource)
              expires_in 15.seconds, public: true
              render json: Spree::V2::Storefront::CampaignSerializer.new(
                resource, params: { host: request.host_with_port, protocol: request.protocol.sub('://', '') }
              ).serializable_hash
            end
          end
        end
      end
    end
  end
end
