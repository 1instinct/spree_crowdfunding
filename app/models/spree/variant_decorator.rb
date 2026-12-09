module Spree
  module VariantDecorator
    def self.prepended(base)
      base.belongs_to :crowdfunding_campaign, class_name: 'Spree::Campaign', optional: true
    end
  end
end

Spree::Variant.prepend(Spree::VariantDecorator) unless Spree::Variant.include?(Spree::VariantDecorator)
