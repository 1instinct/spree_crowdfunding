module SpreeCrowdfunding
  module Decorators
    # The Finalizer refunds charge minus fees itself, then cancels the order. Spree's order
    # cancel calls Payment#cancel! on completed payments, which would refund the full charge a
    # second time, so it is skipped for the duration of that one call (see SpreeCrowdfunding.finalizing).
    module PaymentDecorator
      def cancel!
        return true if SpreeCrowdfunding.finalizing?

        super
      end
    end
  end
end

Spree::Payment.prepend(SpreeCrowdfunding::Decorators::PaymentDecorator) unless Spree::Payment.include?(SpreeCrowdfunding::Decorators::PaymentDecorator)
