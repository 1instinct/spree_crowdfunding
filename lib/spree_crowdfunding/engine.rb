module SpreeCrowdfunding
  class Engine < ::Rails::Engine
    require 'spree/core'

    isolate_namespace Spree
    engine_name 'spree_crowdfunding'

    config.autoload_paths += Dir["#{config.root}/lib"]
    config.generators { |gen| gen.test_framework :rspec }

    def self.activate
      # Decorators live outside the autoload paths and in the SpreeCrowdfunding namespace, so they
      # can never collide with another extension's Spree::OrderDecorator and friends.
      Dir[File.join(__dir__, 'decorators/*_decorator.rb')].sort.each do |klass|
        Rails.application.config.cache_classes ? require(klass) : load(klass)
      end
    end

    config.to_prepare(&method(:activate).to_proc)

    initializer 'spree_crowdfunding.register_ability' do
      require 'spree_crowdfunding/ability'
      Spree::Ability.register_ability(SpreeCrowdfunding::Ability)
    end
  end
end
