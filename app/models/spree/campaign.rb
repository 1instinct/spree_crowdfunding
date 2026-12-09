module Spree
  class Campaign < Spree::Base
    STATUSES = %w[draft live funded failed canceled].freeze
    FUNDING_MODELS = %w[all_or_nothing keep_it_all].freeze
    SLUG_FORMAT = /\A[a-z0-9]+(-[a-z0-9]+)*\z/.freeze
    LOCKED_WHEN_LIVE = %w[currency fee_percent fee_fixed funding_model].freeze

    has_many :reward_tiers, -> { order(:position, :id) },
             class_name: 'Spree::RewardTier', foreign_key: :campaign_id,
             inverse_of: :campaign, dependent: :destroy
    has_many :pledges, class_name: 'Spree::Pledge', foreign_key: :campaign_id,
                       inverse_of: :campaign, dependent: :restrict_with_error
    has_one_attached :image

    accepts_nested_attributes_for :reward_tiers, allow_destroy: true

    validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT }
    validates :name, presence: true
    validates :goal_amount, numericality: { greater_than: 0 }
    validates :currency, presence: true
    validates :status, inclusion: { in: STATUSES }
    validates :funding_model, inclusion: { in: FUNDING_MODELS }
    validates :fee_percent, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
    validates :fee_fixed, numericality: { greater_than_or_equal_to: 0 }
    validates :terms_url, format: { with: %r{\Ahttps?://\S+\z}i, message: 'must be an http(s) URL' }, allow_blank: true
    validate :ends_after_starts
    validate :settings_locked_once_live
    validate :live_deadline_in_future
    validate :tiers_fixed_once_launched

    scope :public_visible, -> { where(status: %w[live funded]) }

    def draft?
      status == 'draft'
    end

    def live?
      status == 'live'
    end

    def final?
      %w[funded failed canceled].include?(status)
    end

    # Accepting pledges right now.
    def open?(now = Time.current)
      live? && (starts_at.nil? || starts_at <= now) && ends_at.present? && ends_at > now
    end

    def due?(now = Time.current)
      live? && ends_at.present? && ends_at <= now
    end

    def goal_reached?
      pledged_amount >= goal_amount
    end

    def percent_funded
      return 0 if goal_amount.to_d.zero?

      (pledged_amount.to_d * 100 / goal_amount.to_d).floor
    end

    def seconds_left(now = Time.current)
      return 0 if ends_at.nil?

      [(ends_at - now).to_i, 0].max
    end

    # Stripe-style processing fee on a charge: percent plus fixed, rounded half up to the currency.
    def fee_for(amount)
      (amount.to_d * fee_percent.to_d / 100 + fee_fixed.to_d).round(currency_exponent, BigDecimal::ROUND_HALF_UP)
    end

    # What a backer gets back when a goal is missed: the charge minus the fee, never negative.
    def refund_for(amount)
      [amount.to_d - fee_for(amount), 0.to_d].max
    end

    def refund_rule_text
      "If this campaign does not reach its goal, each backer is refunded the amount charged minus " \
        "payment processing fees (#{fee_percent.to_d.to_s('F').sub(/\.?0+\z/, '')}% plus " \
        "#{Spree::Money.new(fee_fixed, currency: currency)})."
    end

    # Stored fine print followed by the generated rule, so text and settings cannot drift apart.
    def fine_print_text
      [fine_print.presence, (refund_rule_text if funding_model == 'all_or_nothing')].compact.join("\n\n")
    end

    def launch!
      with_lock do
        errors.clear
        errors.add(:status, "must be draft to launch (is #{status})") unless draft?
        errors.add(:reward_tiers, 'need at least one tier') if reward_tiers.reject(&:marked_for_destruction?).empty?
        unavailable = reward_tiers.reject(&:marked_for_destruction?).reject { |tier| tier.variant&.product&.available? }
        if unavailable.any?
          errors.add(:reward_tiers, "need an available product before launch (#{unavailable.map(&:title).to_sentence})")
        end
        errors.add(:ends_at, 'must be in the future to launch') unless ends_at.present? && ends_at > Time.current
        errors.add(:goal_amount, 'must be greater than 0') unless goal_amount.to_d.positive?
        errors.add(:terms_url, 'is required to launch') if terms_url.blank?
        errors.add(:base, 'needs an active payment method') unless Spree::PaymentMethod.active.exists?
        raise ActiveRecord::RecordInvalid, self if errors.any?

        update!(status: 'live')
      end
      self
    end

    # Draft campaigns are simply closed. A live one is wound down like a missed goal,
    # refunding every backer (see SpreeCrowdfunding::Finalizer).
    def cancel!
      if draft?
        update!(status: 'canceled', finalized_at: Time.current)
      elsif live?
        SpreeCrowdfunding::Finalizer.cancel(self)
      else
        errors.add(:status, "cannot cancel a #{status} campaign")
        raise ActiveRecord::RecordInvalid, self
      end
      self
    end

    # Rebuild the cached counters from pledges so drift cannot persist.
    def recount!
      with_lock do
        counted = pledges.where(status: %w[pledged collected])
        update_columns(pledged_amount: counted.sum(:amount), backers_count: counted.count, updated_at: Time.current)
      end
    end

    private

    def currency_exponent
      ::Money::Currency.find(currency)&.exponent || 2
    end

    def ends_after_starts
      return if starts_at.blank? || ends_at.blank?

      errors.add(:ends_at, 'must be after the start') unless ends_at > starts_at
    end

    # Fees, currency and funding model are part of what backers were shown. Goal and deadline stay editable.
    def settings_locked_once_live
      return if new_record? || status_in_database == 'draft'

      changed_locked = LOCKED_WHEN_LIVE & changed
      changed_locked.each { |attr| errors.add(attr, 'cannot change after the campaign has launched') }
    end

    # Backers pledged against these tiers, so the set cannot change once launched.
    def tiers_fixed_once_launched
      return if new_record? || status_in_database == 'draft'
      return unless reward_tiers.any? { |tier| tier.new_record? || tier.marked_for_destruction? }

      errors.add(:reward_tiers, 'cannot be added or removed after the campaign has launched')
    end

    def live_deadline_in_future
      return unless live? && ends_at_changed? && !status_changed?
      return if ends_at.present? && ends_at > Time.current

      errors.add(:ends_at, 'must stay in the future while the campaign is live')
    end
  end
end
