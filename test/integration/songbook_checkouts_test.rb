require "test_helper"

class SongbookCheckoutTestCase < ActionDispatch::IntegrationTest
  class CheckoutSessions
    attr_reader :params, :options, :checkout
    attr_accessor :offline

    def create(params, options)
      # Reject removed Stripe parameters even when the HTTP call is stubbed.
      @params = Stripe::Checkout::SessionCreateParams.new(**params).to_h
      @options = options
      raise Stripe::APIConnectionError, "offline" if offline

      @checkout = {
        id: "cs_test_#{SecureRandom.hex(6)}", url: "https://checkout.stripe.com/c/pay/example",
        mode: "payment", livemode: false, status: "open", payment_status: "unpaid",
        amount_total: 699, currency: "usd", client_reference_id: params.fetch(:client_reference_id)
      }
    end

    def retrieve(id)
      raise Stripe::APIConnectionError, "offline" if offline
      raise "wrong checkout" unless id == checkout[:id]

      checkout
    end

    def pay
      checkout.merge!(status: "complete", payment_status: "paid", payment_intent: "pi_test_payment")
    end
  end

  setup do
    @sessions = CheckoutSessions.new
    @original_factory = SongbookCheckoutsController.checkout_factory
    gateway = StripeCheckout.new(sessions: @sessions)
    SongbookCheckoutsController.checkout_factory = -> { SongbookCheckout.new(gateway:) }
    @book = with_songbook_checkout do
      Songbook.start_with(*10.times.map { |n| Lyric.create!(title: "Choir #{n}", lyrics: "A winter song") })
    end
  end

  teardown do
    SongbookCheckoutsController.checkout_factory = @original_factory
  end

  private

  def begin_checkout
    get songbook_path(@book)
    post songbook_checkout_path(@book), params: { amount_cents: 1, song_limit: 200 }
    assert_redirected_to "https://checkout.stripe.com/c/pay/example"
    assert_response :see_other
  end

  def notify_stripe(checkout, signed: true, type: "checkout.session.completed")
    body = { id: "evt_test", object: "event", type:, data: { object: checkout.merge(object: "checkout.session") } }.to_json
    time = Time.current.to_i
    secret = signed ? Rails.configuration.x.stripe_webhook_secret : "wrong-secret"
    signature = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{time}.#{body}")
    post stripe_webhook_path, params: body,
      headers: { "CONTENT_TYPE" => "application/json", "Stripe-Signature" => "t=#{time},v1=#{signature}" }
  end
end

class SongbookCheckoutFlowTest < SongbookCheckoutTestCase
  test "the buyer sees limits, pricing and free printing before a hosted one-time payment" do
    with_songbook_checkout do
      assert_checkout_policy
      get songbook_path(@book)
      assert_free_limit_and_upgrade
      begin_private_checkout
      params = @sessions.params
      assert_payment_details(params)
      assert_private_checkout(params)
    end
  end

  test "cancellation, return URLs and repeat clicks cannot grant access or start a second payment" do
    with_songbook_checkout do
      begin_checkout
      id = @sessions.checkout[:id]
      assert_unpaid_returns
      assert_no_difference("SongbookPurchase.count") { begin_checkout }
      assert_equal id, @sessions.checkout[:id]

      assert_other_browser_blocked(id)

      restart_expired_checkout(id)
    end
  end

  private

  def assert_checkout_policy
    get root_path
    assert_includes response.headers["Content-Security-Policy"], "form-action 'self' https://checkout.stripe.com"
  end

  def begin_private_checkout
    begin_checkout
    assert_equal "[FILTERED]", response.filtered_location
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
  end

  def restart_expired_checkout(id)
    @sessions.checkout[:status] = "expired"
    begin_checkout
    assert_not_equal id, @sessions.checkout[:id]
  end

  def assert_free_limit_and_upgrade
    assert_select ".songbook-binder-count", "10 of 10 free songs"
    assert_select "a[href='#{root_path(songbook: @book.token)}']", count: 0
    assert_select ".button-print"
    assert_select "#songbook-capacity.no-print" do
      assert_select "form[action='#{songbook_checkout_path(@book)}'][data-turbo=false] button", "Upgrade for $6.99"
      assert_select "p", /Anyone with the link can edit/
    end
  end

  def assert_payment_details(params)
    assert_equal "payment", params[:mode]
    assert_equal [ "card" ], params[:allowed_payment_method_types]
    assert_not params.key?(:payment_method_types)
    line = params[:line_items].sole
    assert_equal 1, line[:quantity]
    assert_equal 699, line.dig(:price_data, :unit_amount)
    assert_equal "usd", line.dig(:price_data, :currency)
  end

  def assert_private_checkout(params)
    assert_equal SongbookPurchase.sole.reference, @sessions.options[:idempotency_key]
    assert_not_includes params.to_json, @book.token
    assert_not_includes params.to_json, "Choir"
    assert_not @book.reload.upgraded?
  end

  def assert_unpaid_returns
    get @sessions.params[:cancel_url]
    assert_redirected_to songbook_path(@book)
    get @sessions.params[:success_url], params: { paid: true }
    assert_redirected_to songbook_path(@book)
    assert_not @book.reload.upgraded?
  end

  def assert_other_browser_blocked(id)
    another = open_session
    another.get @sessions.params[:success_url]
    another.assert_redirected_to root_path
    another.post songbook_checkout_path(@book)
    another.assert_redirected_to songbook_path(@book)
    assert_equal id, @sessions.checkout[:id]
  end
end

class SongbookCheckoutReturnTest < SongbookCheckoutTestCase
  test "a Stripe lookup on return fulfills before the webhook, even for a guest" do
    with_songbook_checkout do
      begin_checkout
      @sessions.pay
      get @sessions.params[:success_url]
      assert_upgraded_page
      assert_repeat_notification
      append_eleventh_song
    end
  end

  private

  def assert_upgraded_page
    assert_redirected_to songbook_path(@book)
    follow_redirect!
    assert_select "[role=status]", /upgraded/
    assert_select "[data-analytics-page-response='Songbook Upgraded'][data-analytics-props*='book']", 1
    assert_select "[data-contents-heading='Contents']"
    assert_select "[data-preview-mark], form[action='#{songbook_checkout_path(@book)}']", count: 0
    assert_select "a[href='#{root_path(songbook: @book.token)}']"
    assert_equal 100, @book.reload.song_limit
  end

  def assert_repeat_notification
    paid_at = SongbookPurchase.sole.paid_at
    assert_not_nil paid_at
    notify_stripe(@sessions.checkout)
    assert_response :success
    assert_equal paid_at, SongbookPurchase.sole.paid_at
  end

  def append_eleventh_song
    post songbook_checkout_path(@book)
    assert_redirected_to songbook_path(@book)
    post lyrics_path, params: { songbook: @book.token, lyric: { lyrics: "The eleventh song" } }
    assert_redirected_to songbook_path(@book)
    assert_equal 11, @book.entries.count
  end
end

class SongbookPaymentVerificationTest < SongbookCheckoutTestCase
  test "a signed webhook delivers even if the buyer closes the tab and sales are switched off" do
    with_songbook_checkout do
      begin_checkout
      @sessions.pay
      Rails.configuration.x.songbook_checkout_enabled = false
      assert_webhook_upgrade
      assert_idempotent_upgrade
      @sessions.offline = true
      get @sessions.params[:success_url]
      assert_redirected_to songbook_path(@book)
    end
  end

  test "signatures, session identity, mode, currency and paid amount must all match" do
    with_songbook_checkout do
      begin_checkout
      @sessions.pay
      notify_stripe(@sessions.checkout, signed: false)
      assert_response :bad_request
      notify_stripe(@sessions.checkout, type: "customer.created")
      assert_response :success
      assert_mismatches_refused
    end
  end

  test "a retry after an outage uses the same idempotency key and a failed lookup does not unlock" do
    with_songbook_checkout do
      retry_offline_checkout
      @sessions.offline = true
      get @sessions.params[:success_url]
      assert_redirected_to songbook_path(@book)
      assert_not @book.reload.upgraded?
    end
  end

  private

  def assert_webhook_upgrade
    notify_stripe(@sessions.checkout)
    assert_response :success
    assert_equal 100, @book.reload.song_limit
    assert_nil @book.expires_at
    assert_equal 10, @book.lyrics.where(expires_at: nil).count
    assert_equal "pi_test_payment", SongbookPurchase.sole.payment_intent_id
  end

  def assert_idempotent_upgrade
    fulfilled = @book.upgraded_at
    notify_stripe(@sessions.checkout)
    assert_response :success
    assert_equal fulfilled, @book.reload.upgraded_at
  end

  def assert_mismatches_refused
    { payment_status: "unpaid", status: "open", livemode: true, currency: "cad", amount_total: 1,
      client_reference_id: "another", id: "cs_another", payment_intent: nil, mode: "subscription" }.each do |key, value|
      notify_stripe(@sessions.checkout.merge(key => value))
      assert_response :success
      assert_not @book.reload.upgraded?, "accepted mismatched #{key}"
      assert_nil SongbookPurchase.sole.paid_at
    end
  end

  def retry_offline_checkout
    @sessions.offline = true
    post songbook_checkout_path(@book)
    assert_redirected_to songbook_path(@book)
    key = @sessions.options[:idempotency_key]
    assert_nil SongbookPurchase.sole.checkout_session_id
    @sessions.offline = false
    begin_checkout
    assert_equal key, @sessions.options[:idempotency_key]
  end
end
