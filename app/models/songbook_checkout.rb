# One open Stripe session per book. A returning buyer may resume their own
# payment. Someone with the shared book link must never see that session.
class SongbookCheckout
  class Unavailable < StandardError; end
  class InProgress < StandardError; end

  def self.enabled?
    config = Rails.configuration.x
    config.songbook_checkout_enabled == true && StripeCheckout.configured?
  end

  def self.available_for?(book)
    enabled? && !book.upgraded? && book.entries.size >= Songbook::SET_SIZE
  end

  def initialize(gateway: StripeCheckout.new)
    @gateway = gateway
  end

  # A nil result means payment was already confirmed. No remote calls run
  # while the database is locked.
  def start(book, browser_key:, origin:)
    raise Unavailable unless self.class.enabled?

    purchase = SongbookPurchase.reserve(book, browser_key:)
    return if purchase.paid_at?
    return create_checkout(purchase, browser_key:, origin:) unless purchase.checkout_session_id?

    checkout = @gateway.retrieve(purchase.checkout_session_id)
    resume_checkout(purchase, checkout, browser_key:, origin:)
  end

  def confirm(purchase)
    return true if purchase.paid_at?
    return false unless purchase.checkout_session_id? && StripeCheckout.configured?

    purchase.fulfill!(@gateway.retrieve(purchase.checkout_session_id))
    purchase.paid_at?
  end

  private

  def resume_checkout(purchase, checkout, browser_key:, origin:)
    case checkout[:status]
    when "complete" then finish_checkout(purchase, checkout)
    when "expired"
      purchase.restart!(browser_key:)
      create_checkout(purchase, browser_key:, origin:)
    when "open" then resume_payment(purchase, checkout, browser_key)
    else raise Unavailable
    end
  end

  def finish_checkout(purchase, checkout)
    purchase.fulfill!(checkout)
    return if purchase.paid_at?

    raise InProgress
  end

  def resume_payment(purchase, checkout, browser_key)
    raise InProgress unless purchase.browser_key == browser_key

    payment_path(checkout)
  end

  def create_checkout(purchase, browser_key:, origin:)
    raise InProgress unless purchase.browser_key == browser_key

    checkout = @gateway.create(purchase, origin:)
    path = payment_path(checkout)
    purchase.attach!(checkout)
    path
  end

  def payment_path(checkout)
    url = checkout[:url]
    raise Unavailable unless url.is_a?(String) && url.start_with?("https://checkout.stripe.com/")

    url.delete_prefix("https://checkout.stripe.com/")
  end
end
