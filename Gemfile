source 'https://rubygems.org'

gem 'spree', github: '1instinct/spree', branch: 'instinct-dna'
gem 'rails', '~> 6.1.0'
# Rails 6.1 needs Logger loaded before concurrent-ruby 1.3.5+
gem 'concurrent-ruby', '< 1.3.5'

gem 'redis', '~> 4.0'

gemspec
# json 3.x breaks ActiveSupport 6.1 JSON encoding on Ruby 2.7
gem 'json', '< 2.7'
