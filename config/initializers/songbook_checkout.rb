# Keep the existing allowance until the operator has set up both ends of Checkout.
config = Rails.configuration.x
config.songbook_checkout_enabled = ENV.fetch("SONGBOOK_CHECKOUT_ENABLED") {
  Rails.application.credentials.dig(:stripe, :songbooks_enabled)
}.to_s == "true"
config.stripe_secret_key = ENV["STRIPE_SECRET_KEY"].presence || Rails.application.credentials.dig(:stripe, :secret_key)
config.stripe_webhook_secret = ENV["STRIPE_WEBHOOK_SECRET"].presence || Rails.application.credentials.dig(:stripe, :webhook_secret)

Stripe.open_timeout = 5
Stripe.read_timeout = 10
Stripe.write_timeout = 10
