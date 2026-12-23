require "test_helper"

class AboutTest < ActionDispatch::IntegrationTest
  test "visitors can reach About from the footer without a donation URL" do
    with_donation_url(nil) do
      get root_path
      assert_select "footer.site-footer a[href=?]", about_path, text: "About"
      assert_select "main a.button-text", text: "Support PrintLyrics", count: 0

      get about_path
      assert_about_without_donation
    end
  end

  test "Support PrintLyrics links to the configured checkout" do
    checkout_url = "https://donations.example.test/printlyrics"

    with_donation_url(checkout_url) do
      get root_path
      assert_response :success
      assert_select "turbo-frame#lyric_entry + .no-print a[href=?]", checkout_url, text: "Support PrintLyrics"

      get about_path
      assert_response :success
      assert_select "main a.button[href=?]", checkout_url, text: "Support PrintLyrics"
    end
  end

  private

  def with_donation_url(url)
    previous = Rails.configuration.x.donation_url
    Rails.configuration.x.donation_url = url
    yield
  ensure
    Rails.configuration.x.donation_url = previous
  end

  def assert_about_without_donation
    assert_response :success
    assert_select "main h1", "About PrintLyrics"
    assert_select "main a[href='https://bodyclock.fm/']", "Body Clock"
    assert_select "main a[href=?]", feedback_path(reason: "idea"), text: "Send me a note"
    assert_select "main a[href='https://bodyclock.fm/contact']", "find my email on Body Clock"
    assert_select "meta[name='robots'][content='noindex, nofollow']"
    assert_select "main a.button", count: 0
  end
end
