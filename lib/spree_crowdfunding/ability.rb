require 'cancan'

module SpreeCrowdfunding
  # Lets Spree admins manage campaigns. Further roles can be granted the same
  # with `can :manage, Spree::Campaign`.
  class Ability
    include CanCan::Ability

    def initialize(user)
      return unless user.respond_to?(:has_spree_role?) && user.has_spree_role?('admin')

      can :manage, Spree::Campaign
    end
  end
end
