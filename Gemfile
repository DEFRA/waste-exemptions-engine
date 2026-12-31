# frozen_string_literal: true

source "https://rubygems.org", cooldown: 7

# Declare your gem's dependencies in waste_exemptions_engine.gemspec.
# Bundler will treat runtime dependencies like base dependencies, and
# development dependencies will be added by default to the :development group.

# Use Dart Sass with the Sprockets asset pipeline
gem "dartsass-sprockets"

# GOV.UK design system styling
gem "defra_ruby_template", "~> 6.4"
# GOV.UK design system forms
gem "govuk_design_system_formbuilder", "~> 6.4"

gem "matrix"

gem "net-smtp"

gem "activerecord-postgis-adapter", require: false
gem "rgeo-geojson"

group :development do
  gem "rubocop-factory_bot"
  gem "rubocop-rake"
  gem "rubocop-rspec"
  gem "rubocop-rspec_rails"
  gem "spring"
  gem "spring-commands-rspec"
end

group :development, :test do
  gem "bullet"
  gem "defra_ruby_style"
  gem "dotenv-rails"
  gem "faraday-retry"
  gem "pdf-reader"
  gem "pry-byebug"
  gem "rails-controller-testing"
  gem "rspec-html-matchers"
  gem "simplecov", "~> 0.22.0", require: false
  gem "w3c_validators"
end

group :test do
  gem "database_cleaner"
  gem "factory_bot_rails"
  gem "faker"
  gem "parallel_tests"
  gem "rspec-rails"
  gem "timecop"
  gem "vcr"
  gem "webmock"
end

gemspec

gem "defra_ruby_map", ">= 0.2.3"

# Not published to RubyGems, so loaded from GitHub
gem "defra_ruby_padlock",
    git: "https://github.com/DEFRA/defra-ruby-padlock",
    branch: "main"

# Declare any dependencies that are still in development here instead of in
# your gemspec. These might include edge Rails or gems from your path or
# Git. Remember to move these dependencies to your gemspec before releasing
# your gem to rubygems.org.
