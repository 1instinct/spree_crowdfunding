module Spree
  module V2
    module Storefront
      # Public campaign progress. Never includes backer identities or order data.
      # No response caching here: tier availability comes from stock, which changes
      # without touching the campaign row.
      class CampaignSerializer
        include JSONAPI::Serializer

        set_type :campaign
        set_id :slug

        attributes :slug, :name, :summary, :story, :status, :currency, :funding_model,
                   :backers_count, :starts_at, :ends_at, :terms_url

        attribute(:goal_amount) { |campaign| campaign.goal_amount.to_d.to_s('F') }
        attribute(:pledged_amount) { |campaign| campaign.pledged_amount.to_d.to_s('F') }
        attribute(:percent_funded, &:percent_funded)
        attribute(:seconds_left) { |campaign| campaign.seconds_left }
        attribute(:open, &:open?)
        attribute(:fine_print, &:fine_print_text)

        attribute :fees do |campaign|
          {
            percent: campaign.fee_percent.to_d.to_s('F'),
            fixed: campaign.fee_fixed.to_d.to_s('F'),
            currency: campaign.currency
          }
        end

        attribute :image_url do |campaign, params|
          next nil unless campaign.image.attached?

          Rails.application.routes.url_helpers.rails_blob_url(
            campaign.image, host: params[:host], protocol: params[:protocol]
          )
        end

        attribute :tiers do |campaign|
          campaign.reward_tiers.includes(variant: :stock_items).map do |tier|
            remaining = tier.remaining
            {
              id: tier.id,
              variant_id: tier.variant_id,
              title: tier.title,
              description: tier.description,
              price: tier.price.to_d.to_s('F'),
              limit: tier.limit,
              claimed: tier.claimed,
              remaining: remaining,
              sold_out: tier.sold_out?
            }
          end
        end
      end
    end
  end
end
