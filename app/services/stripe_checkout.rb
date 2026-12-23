# Hosted card checkout. Only an opaque order reference goes to Stripe.
class StripeCheckout
  def self.configured?
    config = Rails.configuration.x
    mode = Rails.env.production? ? "live" : "test"
    config.stripe_secret_key.to_s.match?(/\A[rs]k_#{mode}_.+/) &&
      config.stripe_webhook_secret.to_s.match?(/\Awhsec_.+/)
  end

  def initialize(sessions: nil)
    @sessions = sessions
  end

  def create(purchase, origin:)
    params = checkout_params(purchase, origin)
    sessions.create(params, { idempotency_key: purchase.reference }).to_hash
  rescue Stripe::StripeError
    raise SongbookCheckout::Unavailable
  end

  def retrieve(id)
    sessions.retrieve(id).to_hash
  rescue Stripe::StripeError
    raise SongbookCheckout::Unavailable
  end

  private

  def checkout_params(purchase, origin)
    {
      mode: "payment", allowed_payment_method_types: [ "card" ], adaptive_pricing: { enabled: false },
      client_reference_id: purchase.reference,
      **return_urls(origin, purchase.reference),
      expires_at: (purchase.updated_at + 45.minutes).to_i,
      line_items: [ { quantity: 1, price_data: price_data(purchase) } ]
    }
  end

  def return_urls(origin, reference)
    routes = Rails.application.routes.url_helpers
    {
      success_url: origin + routes.songbook_checkout_return_path(reference),
      cancel_url: origin + routes.songbook_checkout_cancel_path(reference)
    }
  end

  def price_data(purchase)
    {
      currency: purchase.currency, unit_amount: purchase.amount_cents,
      product_data: {
        name: "PrintLyrics songbook upgrade",
        description: "One songbook, up to 100 songs with numbered pages and a table of contents."
      }
    }
  end

  def sessions
    @sessions ||= Stripe::StripeClient.new(Rails.configuration.x.stripe_secret_key).v1.checkout.sessions
  end
end
