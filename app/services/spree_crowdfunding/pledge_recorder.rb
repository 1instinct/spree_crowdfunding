module SpreeCrowdfunding
  # Turns a completed tier order into a Pledge, exactly once, and captures its payment.
  # Safe to run again for the same order (a retry returns the existing pledge).
  #
  # Backers are charged at completion (immediate capture). The campaign row lock serialises
  # recording so the counters cannot race. Overselling is prevented earlier, by the stock
  # lock around the checkout transition (see Spree::OrderDecorator).
  class PledgeRecorder
    def self.call(order)
      new(order).call
    end

    def initialize(order)
      @order = order
    end

    def call
      campaign = tier_campaign
      return nil if campaign.nil?

      campaign.with_lock do
        existing = Spree::Pledge.find_by(order_id: @order.id)
        next existing if existing

        pledge = Spree::Pledge.create!(campaign: campaign, order: @order, amount: @order.item_total, status: 'pledged')
        if !capture_payments
          fail_pledge(pledge, 'payment could not be captured')
        else
          campaign.recount!
        end
        pledge
      end
    end

    private

    def tier_campaign
      ids = @order.line_items.map { |line| line.variant&.crowdfunding_campaign_id }.compact.uniq
      return nil if ids.empty?

      Spree::Campaign.find(ids.first)
    end

    def capture_payments
      @order.payments.pending.each(&:capture!)
      @order.reload
      @order.updater.update_payment_state
      @order.payment_state == 'paid'
    rescue Spree::Core::GatewayError, ActiveMerchant::ConnectionError => e
      Rails.logger.error("[crowdfunding] capture failed for order #{@order.number}: #{e.message}")
      false
    end

    def fail_pledge(pledge, reason)
      Rails.logger.warn("[crowdfunding] pledge for order #{@order.number} not counted: #{reason}")
      pledge.update!(status: 'payment_failed')
      @order.reload
      @order.payments.pending.each do |payment|
        begin
          payment.void_transaction!
        rescue StandardError => e
          Rails.logger.error("[crowdfunding] could not void payment #{payment.id}: #{e.message}")
        end
      end
      @order.reload.cancel! if @order.can_cancel?
    end
  end
end
