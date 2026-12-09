require_relative 'lib/spree_crowdfunding/version'

Gem::Specification.new do |s|
  s.name        = 'spree_crowdfunding'
  s.version     = SpreeCrowdfunding::VERSION
  s.summary     = 'Crowdfunding campaigns for Spree with reward tiers, a public progress API and admin UI'
  s.description = 'Spree 4.x extension: campaigns, reward tiers as flagged variants, pledges as orders, a finalizer.'
  s.authors     = ['1instinct']
  s.homepage    = 'https://github.com/1instinct/spree_crowdfunding'
  s.license     = 'BSD-3-Clause'
  s.required_ruby_version = '>= 2.5'

  s.files         = Dir['{app,config,db,lib}/**/*', 'README.md']
  s.require_paths = ['lib']

  s.add_dependency 'spree_core', '~> 4.2'
  s.add_dependency 'spree_api', '~> 4.2'
  s.add_dependency 'spree_backend', '~> 4.2'
  s.add_dependency 'deface', '~> 1.5'

  s.add_development_dependency 'rspec-rails'
  s.add_development_dependency 'pg', '~> 1.1'
  s.add_development_dependency 'ffaker'
  s.add_development_dependency 'factory_bot_rails', '< 6.3'
end
