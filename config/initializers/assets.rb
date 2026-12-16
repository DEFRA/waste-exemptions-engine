# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = "1.0"

# Add additional assets to the asset load path
# Rails.application.config.assets.paths << Emoji.images_path

# Precompile additional assets.
# application.js, application.css, and all non-JS/CSS in app/assets folder are already added.
Rails.application.config.assets.precompile += %w[certificates.css]

# Interactive map init script (loaded per-page on the site-grid-reference page)
Rails.application.config.assets.precompile += %w[waste_exemptions_engine/interactive_map_init.js]

# Payment status script (loaded per-page on the payment-status page)
Rails.application.config.assets.precompile += %w[waste_exemptions_engine/payment_status.js]
