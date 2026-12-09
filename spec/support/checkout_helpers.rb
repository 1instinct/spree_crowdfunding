# Drives a real Spree order through checkout so pledge behaviour is tested against the
# actual state machine, stock, payments and shipments rather than stubs.
module CheckoutHelpers
  def checkout_setup
    @checkout_setup ||= begin
      Spree::Store.default.persisted? || create(:store, default: true)
      create(:stock_location) if Spree::StockLocation.none?
      shipping = create(:shipping_method)
      method = Spree::PaymentMethod.find_by(type: 'Spree::Gateway::Bogus') || create(:credit_card_payment_method, auto_capture: false)
      { shipping: shipping, payment_method: method }
    end
  end

  # An order that has the variants in the cart and sits at the payment step with a
  # payment attached, ready for `order.next` to complete it.
  def build_checkout(*variants, quantity: 1, payment_method: nil)
    setup = checkout_setup
    order = create(:order, user: nil, email: 'backer@example.test', store: Spree::Store.default)
    variants.each { |variant| Spree::Cart::AddItem.call(order: order, variant: variant, quantity: quantity) }
    order.update!(bill_address: create(:address), ship_address: create(:address))
    order.next! until order.state == 'payment' || order.state == 'complete'
    order.reload
    method = payment_method || setup[:payment_method]
    order.payments.create!(amount: order.total, payment_method: method, source: create(:credit_card, payment_method: method), state: 'checkout')
    order
  end

  def complete_checkout!(order)
    order.next! until order.state == 'complete'
    order.reload
  end

  def stock_for(variant)
    variant.stock_items.sum(:count_on_hand)
  end
end

RSpec.configure { |config| config.include CheckoutHelpers }
