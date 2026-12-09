module SpreeCrowdfunding
  module Decorators
    module OrderDecorator
      def self.prepended(base)
        base.has_one :crowdfunding_pledge, class_name: 'Spree::Pledge', foreign_key: :order_id,
                                           inverse_of: :order, dependent: :restrict_with_error
        base.state_machine.after_transition to: :canceled, do: :crowdfunding_cancel_pledge
      end

      def crowdfunding_order?
        line_items.any? { |line| line.variant&.crowdfunding_reward? }
      end

      # Every checkout step goes through `next`. Orders without a reward tier take the plain path.
      def next(*args)
        return super unless crowdfunding_order?

        crowdfunding_checkout(args, bang: false) { super }
      end

      def next!(*args)
        return super unless crowdfunding_order?

        crowdfunding_checkout(args, bang: true) { super }
      end

      private

      # Runs the step under row locks on the tiers' stock items, so two backers racing for the last
      # unit are serialised: the second sees the stock the first took and gets Spree's own
      # insufficient-stock error. The final step also refuses a campaign that is no longer open.
      # The pledge is recorded (and the payment captured) after that transaction commits.
      def crowdfunding_checkout(_args, bang:)
        result = nil
        closed = false
        Spree::Order.transaction(requires_new: true) do
          Spree::StockItem.where(variant_id: line_items.map(&:variant_id)).order(:id).lock.load
          if crowdfunding_final_step? && !crowdfunding_campaigns_open?
            closed = true
          else
            result = yield
          end
        end
        if closed
          errors.add(:base, 'This campaign is no longer accepting pledges')
          raise StateMachines::InvalidTransition.new(self, self.class.state_machines[:state], :next) if bang

          return false
        end
        crowdfunding_record_pledge if result && complete?
        result
      rescue ActiveRecord::RecordInvalid => e
        raise if bang

        reload
        errors.add(:base, e.record.errors.full_messages.to_sentence.presence || e.message)
        false
      end

      def crowdfunding_final_step?
        checkout_steps.length >= 2 && state.to_s == checkout_steps[-2].to_s
      end

      def crowdfunding_campaigns_open?
        ids = line_items.map { |line| line.variant&.crowdfunding_campaign_id }.compact.uniq
        Spree::Campaign.where(id: ids).all?(&:open?)
      end

      # A failure here must never break checkout; the recorder is idempotent and
      # `rake crowdfunding:record_missing` retries any order that slipped through.
      def crowdfunding_record_pledge
        SpreeCrowdfunding::PledgeRecorder.call(self)
      rescue StandardError => e
        Rails.logger.error("[crowdfunding] could not record pledge for order #{number}: #{e.class} #{e.message}")
      end

      def crowdfunding_cancel_pledge
        return if SpreeCrowdfunding.finalizing?

        pledge = Spree::Pledge.find_by(order_id: id)
        return unless pledge&.counted?

        pledge.campaign.with_lock do
          pledge.update!(status: 'canceled')
          pledge.campaign.recount!
        end
      end
    end
  end
end

Spree::Order.prepend(SpreeCrowdfunding::Decorators::OrderDecorator) unless Spree::Order.include?(SpreeCrowdfunding::Decorators::OrderDecorator)
