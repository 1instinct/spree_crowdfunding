require 'spec_helper'

# Host apps on the classic autoloader resolve a bare `BaseController` inside the Spree::Api::V2
# namespace to a different class. The Zeitwerk dummy app cannot reproduce that, so guard the
# source text: controllers must spell their superclass in full.
RSpec.describe 'Crowdfunding API controllers base class' do
  klass = Spree::Api::V2::Storefront::Crowdfunding::CampaignsController

  it 'inherits from Spree::Api::V2::BaseController' do
    expect(klass.superclass).to eq Spree::Api::V2::BaseController
  end

  it 'declares its superclass with a fully qualified name' do
    path = File.expand_path('../../app/controllers/spree/api/v2/storefront/crowdfunding/campaigns_controller.rb', __dir__)
    declaration = File.read(path)[/^\s*class \w+Controller\s*<\s*(\S+)/, 1]
    expect(declaration).to eq '::Spree::Api::V2::BaseController'
  end
end
