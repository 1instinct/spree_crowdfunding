require 'spree_core'
require 'spree_api'
require 'spree_backend'
require 'deface'
require 'spree_crowdfunding/engine'

module SpreeCrowdfunding
  FINALIZING_KEY = :spree_crowdfunding_finalizing

  # True while the Finalizer is cancelling an order whose payment it has already refunded
  # itself (charge minus fees). Spree's own cancel would otherwise refund the whole charge.
  def self.finalizing?
    Thread.current[FINALIZING_KEY] == true
  end

  def self.finalizing
    previous = Thread.current[FINALIZING_KEY]
    Thread.current[FINALIZING_KEY] = true
    yield
  ensure
    Thread.current[FINALIZING_KEY] = previous
  end
end
