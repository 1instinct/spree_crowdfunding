module SpreeCrowdfunding
  module Decorators
    # Rewards are not shipped before the campaign is funded: while the campaign is live a
    # shipment that would be ready stays pending. Other shipments are untouched.
    module ShipmentDecorator
      def determine_state(order)
        state = super
        return state unless state == 'ready'

        held_by_live_campaign?(order) ? 'pending' : state
      end

      private

      def held_by_live_campaign?(order)
        ids = order.line_items.map { |line| line.variant&.crowdfunding_campaign_id }.compact.uniq
        ids.any? && Spree::Campaign.where(id: ids, status: 'live').exists?
      end
    end
  end
end

Spree::Shipment.prepend(SpreeCrowdfunding::Decorators::ShipmentDecorator) unless Spree::Shipment.include?(SpreeCrowdfunding::Decorators::ShipmentDecorator)
