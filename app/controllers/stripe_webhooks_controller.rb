# Stripe posts a signed snapshot without a browser session or CSRF cookie.
class StripeWebhooksController < ActionController::API
  PAYMENT_EVENTS = %w[checkout.session.completed checkout.session.async_payment_succeeded].freeze

  def create
    secret = Rails.configuration.x.stripe_webhook_secret
    return head :service_unavailable if secret.blank?

    event = verified_event(secret)
    fulfill_checkout(event.data.object.to_hash) if PAYMENT_EVENTS.include?(event[:type])
    head :ok
  rescue JSON::ParserError, Stripe::SignatureVerificationError
    head :bad_request
  end

  private

  def verified_event(secret)
    Stripe::Webhook.construct_event(request.raw_post, request.headers["Stripe-Signature"].to_s, secret)
  end

  def fulfill_checkout(checkout)
    return if checkout[:id].blank?

    purchase = SongbookPurchase.find_by(checkout_session_id: checkout[:id])
    purchase&.fulfill!(checkout)
  end
end
