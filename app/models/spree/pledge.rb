module Spree
  class Pledge < Spree::Base
    STATUSES = %w[pledged collected refunded canceled payment_failed].freeze
    COUNTED = %w[pledged collected].freeze

    belongs_to :campaign, class_name: 'Spree::Campaign', inverse_of: :pledges
    belongs_to :order, class_name: 'Spree::Order', inverse_of: :crowdfunding_pledge

    validates :status, inclusion: { in: STATUSES }
    validates :amount, numericality: { greater_than_or_equal_to: 0 }
    validates :order_id, uniqueness: true

    scope :counted, -> { where(status: COUNTED) }

    def counted?
      COUNTED.include?(status)
    end
  end
end
