class SongbookCheckoutsController < ApplicationController
  class_attribute :checkout_factory, default: -> { SongbookCheckout.new }
  rate_limit to: 10, within: 3.minutes, only: :create,
    with: -> { redirect_to root_path, alert: t("songbook_checkouts.limited"), status: :see_other }
  before_action :find_purchase, only: %i[show cancel]
  rescue_from ActiveRecord::RecordNotFound do
    redirect_to root_path, alert: t("songbook_checkouts.missing"), status: :see_other
  end

  def create
    book = Songbook.active.find_by!(token: params[:token])
    return completed(book) if book.upgraded?
    return unavailable(book) unless SongbookCheckout.available_for?(book)

    start_checkout(Songbook.renew_retention!(book.token))
  rescue SongbookCheckout::Unavailable
    unavailable(book)
  rescue SongbookCheckout::InProgress
    redirect_to book, alert: t("songbook_checkouts.busy"), status: :see_other
  end

  def show
    if self.class.checkout_factory.call.confirm(@purchase)
      report_upgrade
      completed(@purchase.songbook)
    else
      pending
    end
  rescue SongbookCheckout::Unavailable
    pending
  end

  def cancel
    return completed(@purchase.songbook) if @purchase.paid_at?

    redirect_to @purchase.songbook, notice: t("songbook_checkouts.canceled"), status: :see_other
  end

  private

  def start_checkout(book)
    browser_key = session[:songbook_buyer] ||= SecureRandom.hex(24)
    origin = Rails.env.production? ? "https://printlyrics.app" : request.base_url
    path = self.class.checkout_factory.call.start(book, browser_key:, origin:)
    return completed(book) unless path

    response.set_header("Referrer-Policy", "no-referrer")
    redirect_to "https://checkout.stripe.com/#{path}", allow_other_host: true, status: :see_other
  end

  def find_purchase
    response.set_header("Referrer-Policy", "no-referrer")
    raise ActiveRecord::RecordNotFound if session[:songbook_buyer].blank?

    @purchase = SongbookPurchase.find_by!(reference: params[:reference], browser_key: session[:songbook_buyer])
    raise ActiveRecord::RecordNotFound unless @purchase.songbook
  end

  # The return link can be opened again, and one purchase is one upgrade.
  def report_upgrade
    return if session[:reported_upgrade] == @purchase.reference

    session[:reported_upgrade] = @purchase.reference
    remember_page_response("Songbook Upgraded", upgrade_source: @purchase.reload.source)
  end

  def completed(book)
    redirect_to book, notice: t("songbook_checkouts.complete"), status: :see_other
  end

  def pending
    redirect_to @purchase.songbook, alert: t("songbook_checkouts.pending"), status: :see_other
  end

  def unavailable(book)
    redirect_to book, alert: t("songbook_checkouts.unavailable"), status: :see_other
  end
end
