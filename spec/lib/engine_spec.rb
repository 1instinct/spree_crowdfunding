require 'spec_helper'

RSpec.describe SpreeCrowdfunding::Engine do
  it 'is named spree_crowdfunding' do
    expect(SpreeCrowdfunding::Engine.engine_name).to eq 'spree_crowdfunding'
  end

  it 'loads against Spree' do
    expect(defined?(Spree::Order)).to be_truthy
  end
end

# Decorators are namespaced under SpreeCrowdfunding so they cannot collide with another extension's
# Spree::OrderDecorator (hosts on the classic autoloader resolve those by name and skip ours).
RSpec.describe 'SpreeCrowdfunding decorators' do
  {
    Spree::Order => 'OrderDecorator', Spree::LineItem => 'LineItemDecorator', Spree::Shipment => 'ShipmentDecorator',
    Spree::Variant => 'VariantDecorator', Spree::Price => 'PriceDecorator', Spree::Payment => 'PaymentDecorator'
  }.each do |klass, name|
    it "prepends SpreeCrowdfunding::Decorators::#{name} to #{klass}" do
      expect(klass.ancestors).to include("SpreeCrowdfunding::Decorators::#{name}".constantize)
    end
  end

  it 'leaves the Spree namespace free of decorator files from this gem' do
    expect(Dir[File.expand_path('../../app/models/spree/*_decorator.rb', __dir__)]).to be_empty
  end
end
