require 'spec_helper'

RSpec.describe SpreeCrowdfunding::Engine do
  it 'is named spree_crowdfunding' do
    expect(SpreeCrowdfunding::Engine.engine_name).to eq 'spree_crowdfunding'
  end

  it 'loads against Spree' do
    expect(defined?(Spree::Order)).to be_truthy
  end
end
