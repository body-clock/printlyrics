require "test_helper"
require "rake"

class SetlistsRakeTest < ActiveSupport::TestCase
  test "the report follows lists through to paid books without naming a song" do
    create_upgraded_setlist
    Setlist.create!(created_at: 40.days.ago)

    output = run_task("setlists:report")
    [ "1  Setlists pasted", "2  Songs listed", "1  Songs not found", "1  Songbooks made", "1  Paid upgrades" ].each do |line|
      assert_includes output, line
    end
    assert_no_match(/tune/i, output)
  end

  test "the nightly purge reports unused setlists" do
    Setlist.create!(created_at: 31.days.ago)
    assert_includes run_task("lyrics:purge_expired"), "Deleted 1 unused setlist."
    assert_equal 0, Setlist.count
  end

  private

  def run_task(name)
    Rails.application.load_tasks unless Rake::Task.task_defined?(name)
    Rake::Task[name].reenable
    capture_io { Rake::Task[name].invoke }.first
  end

  def create_upgraded_setlist
    setlist = Setlist.create!
    setlist.songs.create!(query: "Secret tune", title: "Secret tune", lyrics: "Line", position: 1, status: "pasted")
    setlist.songs.create!(query: "Lost tune", position: 2, status: "missing")
    book = setlist.fill_book!
    SongbookPurchase.reserve(book, browser_key: "browser").update!(paid_at: Time.current, checkout_session_id: "cs_test", payment_intent_id: "pi_test")
  end
end
