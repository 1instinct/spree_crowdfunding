module SpreeCrowdfunding
  # Resolves a campaign exactly once, from any scheduler or an admin.
  #
  #   Finalizer.call(campaign)   -> :funded | :failed | :not_due | :already_final
  #   Finalizer.cancel(campaign) -> :canceled | :already_final
  #
  # Phase 1 claims the outcome under the campaign row lock, so two processes cannot both
  # decide. Phase 2 settles pledges one at a time and is safe to re-run: a pledge whose refund
  # failed stays `pledged`, and calling again retries just those (returning the campaign's
  # status symbol rather than :already_final).
  #
  # Refunds go through the payment gateway, so they are deliberately NOT inside a database
  # transaction (a rollback after a refund would forget it and refund twice). Instead each
  # pledge is guarded by a Postgres advisory lock, and the amount still owed is always
  # recomputed from the refunds already recorded.
  class Finalizer
    REFUND_REASON = 'Crowdfunding goal not reached'.freeze
    LOCK_NAMESPACE = 7_301

    def self.call(campaign, force: false)
      new(campaign).call(force: force)
    end

    def self.cancel(campaign)
      new(campaign).cancel
    end

    # Live campaigns whose deadline has passed. What `rake crowdfunding:finalize_due` walks.
    def self.due(now = Time.current)
      Spree::Campaign.where(status: 'live').where('ends_at <= ?', now)
    end

    def initialize(campaign)
      @campaign = campaign
    end

    def call(force: false)
      outcome = claim(force: force)
      case outcome
      when :not_due then :not_due
      when :already_final then retry_pending
      else
        settle(outcome)
        outcome
      end
    end

    def cancel
      claimed = @campaign.with_lock do
        next false unless @campaign.live?

        @campaign.update_columns(status: 'canceled', finalized_at: Time.current, updated_at: Time.current)
        true
      end
      return retry_pending unless claimed

      settle(:canceled)
      :canceled
    end

    private

    def claim(force:)
      @campaign.with_lock do
        next :already_final unless @campaign.live?
        next :not_due unless force || @campaign.due?

        @campaign.recount!
        funded = @campaign.backers_count.positive? &&
                 (@campaign.goal_reached? || @campaign.funding_model == 'keep_it_all')
        status = funded ? 'funded' : 'failed'
        @campaign.update_columns(status: status, finalized_at: Time.current, updated_at: Time.current)
        status.to_sym
      end
    end

    def pending_ids
      Spree::Pledge.where(campaign_id: @campaign.id, status: 'pledged').order(:id).pluck(:id)
    end

    # A campaign finalized earlier whose pledges were not all settled (a refund failed).
    def retry_pending
      @campaign.reload
      return :already_final unless @campaign.final? && pending_ids.any?

      outcome = @campaign.status.to_sym
      settle(outcome)
      outcome
    end

    def settle(outcome)
      pending_ids.each do |id|
        with_pledge_lock(id) do
          outcome == :funded ? collect(id) : refund(id)
        end
      end
      @campaign.recount!
    end

    def collect(pledge_id)
      pledge = Spree::Pledge.find(pledge_id)
      return unless pledge.status == 'pledged'

      pledge.update!(status: 'collected')
      order = pledge.order
      order.shipments.each { |shipment| shipment.update!(order) }
      order.update_with_updater!
    rescue StandardError => e
      Rails.logger.error("[crowdfunding] could not collect pledge #{pledge_id}: #{e.class} #{e.message}")
    end

    # Refunds charge minus fees on each completed payment, then cancels the order (restock).
    # A failure is logged with the pledge id and leaves it `pledged` for a retry.
    def refund(pledge_id)
      pledge = Spree::Pledge.find(pledge_id)
      return unless pledge.status == 'pledged'

      order = pledge.order
      order.payments.completed.order(:id).each do |payment|
        owed = @campaign.refund_for(payment.amount) - payment.refunds.sum(:amount)
        Spree::Refund.create!(payment: payment, amount: owed, reason: refund_reason) if owed.positive?
      end
      refunded = Spree::Refund.where(payment_id: order.payments.select(:id)).sum(:amount)

      SpreeCrowdfunding.finalizing { order.reload.cancel! if order.can_cancel? }
      pledge.update!(status: 'refunded', refunded_amount: refunded)
    rescue StandardError => e
      Rails.logger.error("[crowdfunding] refund failed for pledge #{pledge_id}: #{e.class} #{e.message}")
    end

    def refund_reason
      Spree::RefundReason.find_or_create_by!(name: REFUND_REASON) { |reason| reason.mutable = false }
    end

    def with_pledge_lock(pledge_id)
      connection = Spree::Pledge.connection
      locked = connection.select_value("SELECT pg_try_advisory_lock(#{LOCK_NAMESPACE}, #{pledge_id.to_i})")
      return unless locked == true || locked == 't'

      begin
        yield
      ensure
        connection.execute("SELECT pg_advisory_unlock(#{LOCK_NAMESPACE}, #{pledge_id.to_i})")
      end
    end
  end
end
