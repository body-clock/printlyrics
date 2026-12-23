require "test_helper"
require_relative "songbook_checkouts_test"

class SetlistPurchaseTest < SongbookCheckoutTestCase
  setup do
    with_songbook_checkout do
      @setlist = Setlist.create!
      1.upto(13) { |n| @setlist.songs.create!(query: "Tune #{n}", title: "Tune #{n}", lyrics: "Line", position: n, status: "pasted") }
      @book = @setlist.fill_book!
    end
  end

  test "a paid webhook adds every waiting song once with the tab closed" do
    with_songbook_checkout do
      begin_checkout
      @sessions.pay
      2.times { notify_stripe(@sessions.checkout) }
      assert_response :success
      assert_equal (1..13).map { |n| "Tune #{n}" }, @book.reload.entries.map { |entry| entry.lyric.title }
      assert_equal 13, @book.lyrics.where(expires_at: nil).count
      get songbook_path(@book)
      assert_select ".setlist-return form", count: 0
    end
  end

  test "a delivery failure keeps the payment and leaves a free way to add the songs" do
    with_songbook_checkout do
      begin_checkout
      @sessions.pay
      with_failing_delivery { notify_stripe(@sessions.checkout) }
      assert_response :success
      assert_not_nil SongbookPurchase.sole.paid_at
      assert_equal 10, @book.entries.count
      add_waiting_songs_manually
    end
  end

  test "only the buyer's confirmed return reports the upgrade and what it was for" do
    with_songbook_checkout do
      begin_checkout
      assert_return_without_upgrade_event
      @sessions.pay
      notify_stripe(@sessions.checkout)
      assert_setlist_upgrade_event
      assert_return_without_upgrade_event
    end
  end

  test "an unpaid checkout adds nothing" do
    with_songbook_checkout do
      begin_checkout
      notify_stripe(@sessions.checkout)
      post songbook_setlist_path(@setlist)
      assert_equal 10, @book.entries.count
    end
  end

  private

  def with_failing_delivery
    original = Setlist.instance_method(:fill_book!)
    Setlist.define_method(:fill_book!) { raise ActiveRecord::StatementInvalid, "database is locked" }
    yield
  ensure
    Setlist.define_method(:fill_book!, original)
  end

  def add_waiting_songs_manually
    get songbook_path(@book)
    assert_select ".setlist-return form[action='#{songbook_setlist_path(@setlist)}'] button", "Add 3 songs from your setlist"
    post songbook_setlist_path(@setlist)
    assert_equal 13, @book.entries.count
  end

  def assert_return_without_upgrade_event
    get @sessions.params[:success_url]
    follow_redirect!
    assert_select "[data-analytics-page-response='Songbook Upgraded']", count: 0
  end

  def assert_setlist_upgrade_event
    get @sessions.params[:success_url]
    follow_redirect!
    assert_select "[data-analytics-page-response='Songbook Upgraded'][data-analytics-props*='setlist']", 1
    assert_select ".flash, [role=status]", text: /\A\W*setlist\W*\z/, count: 0
  end
end
