module Spree
  module OrderDecorator
    def self.prepended(base)
      base.has_one :crowdfunding_pledge, class_name: 'Spree::Pledge', foreign_key: :order_id,
                                         inverse_of: :order, dependent: :restrict_with_error
    end
  end
end

Spree::Order.prepend(Spree::OrderDecorator) unless Spree::Order.include?(Spree::OrderDecorator)
