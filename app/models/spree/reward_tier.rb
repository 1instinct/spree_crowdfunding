module Spree
  class RewardTier < Spree::Base
    belongs_to :campaign, class_name: 'Spree::Campaign', inverse_of: :reward_tiers
    belongs_to :variant, class_name: 'Spree::Variant'

    validates :title, presence: true
    validates :variant, presence: true
    validates :variant_id, uniqueness: true
    validates :limit, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    validate :variant_not_in_use_elsewhere

    after_save :flag_variant
    after_save { SpreeCrowdfunding::TierStock.sync(self) }
    after_destroy :unflag_variant

    def price
      variant.price_in(campaign.currency).amount
    end

    # Units sold across live pledges (pledged or collected).
    def claimed
      Spree::LineItem.joins(order: :crowdfunding_pledge)
                     .where(variant_id: variant_id, spree_pledges: { status: %w[pledged collected] })
                     .sum(:quantity)
    end

    # Units still available according to Spree stock; nil when the tier has no cap.
    def remaining
      return nil if limit.nil?

      [variant.stock_items.sum(:count_on_hand), 0].max
    end

    def sold_out?
      !limit.nil? && remaining <= 0
    end

    private

    def variant_not_in_use_elsewhere
      return if variant.nil? || variant.crowdfunding_campaign_id.nil?
      return if variant.crowdfunding_campaign_id == campaign_id

      errors.add(:variant, 'already belongs to another campaign')
    end

    def flag_variant
      variant.update_columns(crowdfunding_reward: true, crowdfunding_campaign_id: campaign_id)
    end

    def unflag_variant
      variant&.update_columns(crowdfunding_reward: false, crowdfunding_campaign_id: nil)
    end
  end
end
