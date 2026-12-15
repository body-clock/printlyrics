# Stripe posts a signed snapshot without a browser session or CSRF cookie.
class StripeWebhooksController < ActionController::API
  def create
    secret = Rails.configuration.x.stripe_webhook_secret
    return head :service_unavailable if secret.blank?

    event = Stripe::Webhook.construct_event(request.raw_post, request.headers["Stripe-Signature"].to_s, secret)
    if %w[checkout.session.completed checkout.session.async_payment_succeeded].include?(event[:type])
      checkout = event.data.object.to_hash
      if checkout[:id].present?
        purchase = SongbookPurchase.find_by(checkout_session_id: checkout[:id])
        purchase&.fulfill!(checkout)
      end
    end
    head :ok
  rescue JSON::ParserError, Stripe::SignatureVerificationError
    head :bad_request
  end
end
