module SpreeCrowdfunding
  # Makes Spree stock the single source of a tier's cap. A tier with a limit gets
  # non-backorderable stock equal to what is left of that limit; one without is backorderable.
  class TierStock
    def self.sync(tier)
      variant = tier.variant
      items = variant.stock_items.order(:id).to_a
      return if items.empty?

      if tier.limit.nil?
        items.each { |item| item.update!(backorderable: true) }
      else
        variant.update_columns(track_inventory: true)
        left = [tier.limit - tier.claimed, 0].max
        items.each_with_index do |item, index|
          item.update!(backorderable: false)
          item.set_count_on_hand(index.zero? ? left : 0)
        end
      end
    end
  end
end
