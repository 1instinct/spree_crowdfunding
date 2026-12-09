require 'csv'

module Spree
  module Admin
    class CampaignsController < ResourceController
      CSV_FORMULA_PREFIX = /\A[=+\-@\t\r]/.freeze
      LOCKED_WHEN_LIVE = %i[currency fee_percent fee_fixed funding_model].freeze

      def launch
        @campaign.launch!
        flash[:success] = 'Campaign launched'
      rescue ActiveRecord::RecordInvalid
        flash[:error] = @campaign.errors.full_messages.to_sentence
      ensure
        redirect_to spree.admin_campaign_path(@campaign)
      end

      def cancel
        @campaign.cancel!
        flash[:success] = 'Campaign canceled and backers refunded'
      rescue ActiveRecord::RecordInvalid
        flash[:error] = @campaign.errors.full_messages.to_sentence
      ensure
        redirect_to spree.admin_campaign_path(@campaign)
      end

      # Resolves the campaign now, ahead of its deadline.
      def finalize
        outcome = SpreeCrowdfunding::Finalizer.call(@campaign, force: true)
        if outcome == :already_final
          flash[:error] = "Campaign is already #{@campaign.reload.status}"
        else
          flash[:success] = "Campaign #{outcome}"
        end
        redirect_to spree.admin_campaign_path(@campaign)
      end

      def show
        @pledges = @campaign.pledges.includes(order: :user).order(id: :desc)
      end

      def pledges
        rows = @campaign.pledges.where(status: %w[pledged collected]).includes(order: { ship_address: %i[country state] }).order(:id)
        send_data pledges_csv(rows), type: 'text/csv', disposition: "attachment; filename=\"#{@campaign.slug}-pledges.csv\""
      end

      protected

      def collection
        super.order(created_at: :desc)
      end

      def location_after_save
        spree.admin_campaign_path(@campaign)
      end

      def permitted_resource_params
        raw = params.fetch(:campaign, ActionController::Parameters.new)
        attrs = %i[name summary story goal_amount starts_at ends_at terms_url fine_print image]
        attrs << :slug if @campaign.new_record? || @campaign.draft?
        attrs += %i[currency fee_percent fee_fixed funding_model] if @campaign.new_record? || @campaign.draft?
        tier_attrs = %i[id title description position limit ships variant_id new_price _destroy]
        permitted = raw.permit(*attrs, reward_tiers_attributes: tier_attrs)
        if permitted[:reward_tiers_attributes]
          rows = permitted[:reward_tiers_attributes].to_h.reject { |_, v| v[:id].blank? && v[:title].blank? }
          permitted[:reward_tiers_attributes] = rows
        end
        permitted
      end

      private

      def pledges_csv(rows)
        CSV.generate do |csv|
          csv << ['Order', 'Email', 'Amount', 'Status', 'Ship to name', 'Address 1', 'Address 2', 'City', 'State', 'Postal code', 'Country']
          rows.each do |pledge|
            order = pledge.order
            a = order.ship_address
            csv << [order.number, order.email, pledge.amount.to_d.to_s('F'), pledge.status,
                    a&.full_name, a&.address1, a&.address2, a&.city, a&.state&.abbr || a&.state_name, a&.zipcode, a&.country&.iso].map { |cell| safe_cell(cell) }
          end
        end
      end

      # Spreadsheet apps run cells that start with = + - @ as formulas.
      def safe_cell(value)
        text = value.to_s
        text.match?(CSV_FORMULA_PREFIX) ? "'#{text}" : text
      end
    end
  end
end
