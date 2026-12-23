# The book and the purchase stay separate so a shared link can expose the
# upgrade without ever exposing who paid or how they checked out.
class SongbookPurchase < ApplicationRecord
  AMOUNT_CENTS = 699
  CURRENCY = "usd"

  belongs_to :songbook, optional: true

  def self.reserve(book, browser_key:)
    book.with_lock do
      purchase = find_or_initialize_by(songbook: book)
      # A failed API call never handed out a URL. Retire that attempt before
      # its fixed expiry falls below Stripe's minimum session duration.
      if purchase.new_record? || (!purchase.checkout_session_id? && purchase.updated_at < 10.minutes.ago)
        purchase.assign_attempt(browser_key)
        purchase.save!
      end
      purchase
    end
  end

  def restart!(browser_key:)
    previous_reference = reference
    with_lock do
      raise SongbookCheckout::InProgress if paid_at? || reference != previous_reference

      assign_attempt(browser_key)
      save!
    end
  end

  def attach!(checkout)
    with_lock do
      unless checkout[:id].present? && checkout[:client_reference_id] == reference &&
          (checkout_session_id.nil? || checkout_session_id == checkout[:id]) && !paid_at?
        raise SongbookCheckout::Unavailable
      end
      update!(checkout_session_id: checkout[:id])
    end
  end

  # Both the signed webhook and the browser return (after a server-side Stripe
  # lookup) use this transaction. A redirect or an unpaid Session grants nothing.
  def fulfill!(checkout)
    paid = with_lock do
      next false if paid_at? || !confirmed?(checkout)

      songbook.upgrade!
      update!(paid_at: Time.current, payment_intent_id: checkout[:payment_intent])
      true
    end
    deliver_waiting_songs if paid
    paid
  end

  # What the buyer was adding: payment places the songs a pasted list left waiting.
  def source
    songbook.setlist&.songs&.exists?(placed_at: paid_at..) ? "setlist" : "book"
  end

  def assign_attempt(browser_key)
    assign_attributes(reference: SecureRandom.hex(24), browser_key:, checkout_session_id: nil,
      amount_cents: AMOUNT_CENTS, currency: CURRENCY)
  end

  private

  # The payment is already recorded. If this fails the book still offers the
  # waiting songs, so the buyer can add them with one click.
  def deliver_waiting_songs
    songbook.setlist&.fill_book!
  rescue StandardError => error
    Honeybadger.notify(error)
  end

  def confirmed?(checkout)
    matches_purchase?(checkout) && paid_in_full?(checkout) && valid_payment_intent?(checkout)
  end

  def matches_purchase?(checkout)
    songbook.present? && checkout_session_id.present? &&
      checkout[:id] == checkout_session_id && checkout[:client_reference_id] == reference
  end

  def paid_in_full?(checkout)
    checkout[:mode] == "payment" && checkout[:livemode] == Rails.env.production? &&
      checkout[:status] == "complete" && checkout[:payment_status] == "paid" &&
      checkout[:amount_total] == amount_cents && checkout[:currency] == currency
  end

  def valid_payment_intent?(checkout)
    checkout[:payment_intent].is_a?(String) && checkout[:payment_intent].present?
  end
end
