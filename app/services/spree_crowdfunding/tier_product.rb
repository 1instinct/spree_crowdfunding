module SpreeCrowdfunding
  # Creates an ordinary Spree product, nothing crowdfunding-specific, so a tier can be made from
  # the campaign form. The flag that marks the variant as a reward is set by RewardTier.
  class TierProduct
    def self.create_variant(title:, price:, currency:)
      product = Spree::Product.new(
        name: title,
        shipping_category: Spree::ShippingCategory.first || Spree::ShippingCategory.create!(name: 'Default'),
        available_on: Time.current,
        price: price
      )
      product.stores = [Spree::Store.default] if Spree::Store.default.persisted?
      product.save!
      if currency.present? && currency != Spree::Config[:currency]
        product.master.prices.create!(amount: price, currency: currency)
      end
      product.master
    end
  end
end
