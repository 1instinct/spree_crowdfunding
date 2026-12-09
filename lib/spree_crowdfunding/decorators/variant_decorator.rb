module SpreeCrowdfunding
  module Decorators
    module VariantDecorator
      def self.prepended(base)
        base.belongs_to :crowdfunding_campaign, class_name: 'Spree::Campaign', optional: true
      end
    end
  end
end

Spree::Variant.prepend(SpreeCrowdfunding::Decorators::VariantDecorator) unless Spree::Variant.include?(SpreeCrowdfunding::Decorators::VariantDecorator)
