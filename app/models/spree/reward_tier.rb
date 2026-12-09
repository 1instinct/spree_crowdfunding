module Spree
  class RewardTier < Spree::Base
    belongs_to :campaign, class_name: 'Spree::Campaign', inverse_of: :reward_tiers
    belongs_to :variant, class_name: 'Spree::Variant', optional: true

    # Set on a new tier with no variant: an ordinary product is created for it (see TierProduct).
    attr_accessor :new_price

    validates :title, presence: true
    before_validation :build_product_variant, on: :create
    validates :variant, presence: true
    validates :variant_id, uniqueness: true, allow_nil: true
    validates :limit, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    validate :variant_not_in_use_elsewhere
    validate :commitments_fixed_once_launched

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

    def build_product_variant
      return if variant_id.present? || new_price.blank?

      self.variant = SpreeCrowdfunding::TierProduct.create_variant(title: title, price: new_price, currency: campaign&.currency)
    end

    # Cap, product and shipping behaviour are what backers pledged against.
    def commitments_fixed_once_launched
      return if new_record? || campaign.nil? || campaign.status == 'draft'

      %w[variant_id limit ships].each do |attr|
        errors.add(attr, 'cannot change after the campaign has launched') if will_save_change_to_attribute?(attr)
      end
    end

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
