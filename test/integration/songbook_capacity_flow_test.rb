require "test_helper"

class SongbookCapacityFlowTest < ActionDispatch::IntegrationTest
  test "no offer or smaller limit without an enabled, fully configured checkout" do
    book = Songbook.start_with(*sheets(9))
    get songbook_path(book)
    assert_select "form[action='#{songbook_checkout_path(book)}']", count: 0
    assert_no_difference "SongbookPurchase.count" do
      post songbook_checkout_path(book)
      assert_redirected_to songbook_path(book)
      assert_incomplete_checkout(book)
    end
  end

  test "draft, expired and unknown books cannot start a checkout" do
    with_songbook_checkout do
      book = Songbook.start_with(*sheets(1))
      get songbook_path(book)
      assert_select "form[action='#{songbook_checkout_path(book)}']", count: 0
      assert_no_difference "SongbookPurchase.count" do
        post songbook_checkout_path(book)
        assert_redirected_to songbook_path(book)
        assert_missing_book_redirects(book)
      end
    end
  end

  test "legacy books keep the former free allowance and the option to upgrade" do
    book = Songbook.start_with(*sheets(11))
    with_songbook_checkout do
      get songbook_path(book)
      assert_select ".songbook-binder-count", "11 of 25 free songs"
      assert_select "form[action='#{songbook_checkout_path(book)}']"
      assert_select "a[href='#{root_path(songbook: book.token)}']"
      post lyrics_path, params: { songbook: book.token, lyric: { lyrics: "Another song" } }
      assert_redirected_to songbook_path(book)
      assert_equal 12, book.entries.count
    end
  end

  test "new book creation and stale entry forms enforce ten songs without losing submitted lyrics" do
    with_songbook_checkout do
      post songbooks_path, params: { lyric_tokens: sheets(13).map(&:token), then: "add_song", upgraded_at: Time.current, free_song_limit: 100 }
      book = Songbook.last
      assert_redirected_to songbook_path(book)
      assert_equal 10, book.entries.count
      get root_path(songbook: book.token)
      assert_redirected_to songbook_path(book)
      submit_extra_sheet(book)
    end
  end

  test "both versions of the public guide describe the actual offer when enabled" do
    with_songbook_checkout do
      [ print_a_songbook_path, "/print-a-songbook.md" ].each do |path|
        get path
        assert_response :success
        assert_includes response.body, "10 songs for free"
        assert_includes response.body, "$6.99"
        assert_includes response.body, "100 songs"
        assert_includes response.body, "Upgraded books have no expiry"
      end
    end
  end

  private

  def sheets(count)
    Array.new(count) { |index| Lyric.create!(lyrics: "Song #{index}") }
  end

  def assert_incomplete_checkout(book)
    with_songbook_checkout do
      Rails.configuration.x.stripe_webhook_secret = nil
      assert_equal 25, Songbook.new_book_limit
      post songbook_checkout_path(book)
      assert_redirected_to songbook_path(book)
      post stripe_webhook_path
      assert_response :service_unavailable
    end
  end

  def assert_missing_book_redirects(book)
    book.append!(sheets(1).first)
    book.update!(expires_at: 1.minute.ago)
    post songbook_checkout_path(book)
    assert_redirected_to root_path
    post songbook_checkout_path("invalid")
    assert_redirected_to root_path
  end

  def submit_extra_sheet(book)
    post lyrics_path, params: { songbook: book.token, lyric: { lyrics: "An extra song" } }
    assert_redirected_to lyric_path(Lyric.last)
    follow_redirect!
    assert_select "[role=alert]", /already holds 10 songs/
    assert_select "a[href='#{songbook_path(book)}']", /Back to your songbook/
    assert_select ".stanza", "An extra song"
    assert_equal 10, book.entries.count
  end
end
