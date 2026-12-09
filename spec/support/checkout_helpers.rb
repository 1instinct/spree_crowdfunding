# Drives a real Spree order through checkout so pledge behaviour is tested against the
# actual state machine, stock, payments and shipments rather than stubs.
module CheckoutHelpers
  # Must run before any variant is created: stock items are made per stock location.
  def checkout_setup
    @checkout_setup ||= begin
      Spree::Store.default.persisted? || create(:store, default: true)
      create(:country) if Spree::Country.none?
      create(:global_zone, name: 'GlobalZone') unless Spree::Zone.find_by(name: 'GlobalZone')
      create(:shipping_category) if Spree::ShippingCategory.none?
      create(:stock_location) if Spree::StockLocation.none?
      shipping = Spree::ShippingMethod.first || create(:shipping_method)
      method = Spree::PaymentMethod.find_by(type: 'Spree::Gateway::Bogus') || create(:credit_card_payment_method, auto_capture: false)
      { shipping: shipping, payment_method: method }
    end
  end

  # An order that has the variants in the cart and sits at the payment step with a
  # payment attached, ready for `order.next` to complete it.
  def build_checkout(*variants, quantity: 1, payment_method: nil, shipping_cost: 0)
    setup = checkout_setup
    order = create(:order, user: nil, email: 'backer@example.test', store: Spree::Store.default)
    variants.each { |variant| Spree::Cart::AddItem.call(order: order, variant: variant, quantity: quantity) }
    order.update!(bill_address: create(:address), ship_address: create(:address))
    order.next! until order.state == 'payment' || order.state == 'complete'
    order.reload
    if shipping_cost.positive?
      order.shipments.each { |shipment| shipment.update_columns(cost: shipping_cost) }
      order.update_with_updater!
    end
    method = payment_method || setup[:payment_method]
    order.payments.create!(amount: order.total, payment_method: method, source: create(:credit_card, payment_method: method), state: 'checkout')
    order
  end

  # A variant with real stock, so its inventory units are on hand rather than backordered.
  def stocked_variant(count = 10, **attrs)
    create(:variant, **attrs).tap { |variant| variant.stock_items.each { |item| item.set_count_on_hand(count) } }
  end

  # Advances an order step by step; true when it ended up complete.
  def try_complete(order)
    loop do
      break unless order.next
      break if order.complete?
    end
    order.complete?
  end

  def complete_checkout!(order)
    order.next! until %w[complete canceled].include?(order.state)
    order.reload
  end

  def capturing_payment_method
    Spree::PaymentMethod.find_by(type: 'Spree::Gateway::Bogus', auto_capture: true) ||
      create(:credit_card_payment_method, auto_capture: true, name: 'Auto capture')
  end

  def stock_for(variant)
    variant.stock_items.sum(:count_on_hand)
  end
end

RSpec.configure do |config|
  config.include CheckoutHelpers
  config.before { checkout_setup }
end
