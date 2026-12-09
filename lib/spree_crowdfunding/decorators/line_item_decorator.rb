module SpreeCrowdfunding
  module Decorators
    # Cart rules for reward tiers. Only flagged variants (and orders that already hold one) are
    # affected; a normal order of normal products takes none of these branches.
    module LineItemDecorator
      def self.prepended(base)
        base.validate :crowdfunding_cart_rules, if: :crowdfunding_rules_apply?
      end

      private

      def crowdfunding_rules_apply?
        return false if variant.nil? || order.nil?

        new_record? || variant_id_changed? || quantity_changed?
      end

      def crowdfunding_cart_rules
        siblings = order.line_items.reject { |line| line.equal?(self) || (persisted? && line.id == id) || line.marked_for_destruction? }
        tier_line = variant.crowdfunding_reward?
        sibling_tiers = siblings.select { |line| line.variant&.crowdfunding_reward? }

        if tier_line
          campaign = variant.crowdfunding_campaign
          unless campaign&.open?
            errors.add(:base, 'This reward is not accepting pledges right now')
            return
          end
          if siblings.any? { |line| !line.variant&.crowdfunding_reward? }
            errors.add(:base, 'A pledge must be placed in a separate order from other products')
          elsif sibling_tiers.any? { |line| line.variant.crowdfunding_campaign_id != campaign.id }
            errors.add(:base, 'A pledge can only include rewards from one campaign')
          end
        elsif sibling_tiers.any?
          errors.add(:base, 'A pledge must be placed in a separate order from other products')
        end
      end
    end
  end
end

Spree::LineItem.prepend(SpreeCrowdfunding::Decorators::LineItemDecorator) unless Spree::LineItem.include?(SpreeCrowdfunding::Decorators::LineItemDecorator)
