module SpreeCrowdfunding
  module Decorators
    # A tier's price is what backers saw when they pledged, so it stays put once the campaign has
    # launched. Prices of every other variant are untouched.
    module PriceDecorator
      def self.prepended(base)
        base.validate :crowdfunding_price_locked, on: :update
      end

      private

      def crowdfunding_price_locked
        return unless will_save_change_to_amount? || will_save_change_to_currency?
        return unless variant&.crowdfunding_reward?

        campaign = variant.crowdfunding_campaign
        return if campaign.nil? || campaign.draft?

        errors.add(:amount, 'cannot change for a reward after its campaign has launched')
      end
    end
  end
end

Spree::Price.prepend(SpreeCrowdfunding::Decorators::PriceDecorator) unless Spree::Price.include?(SpreeCrowdfunding::Decorators::PriceDecorator)
