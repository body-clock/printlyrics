require "test_helper"

class SetlistTest < ActiveSupport::TestCase
  test "the book takes the first songs in order and an upgrade takes the rest" do
    with_songbook_checkout do
      setlist = found_setlist(13)
      setlist.songs.second.skip!(true)
      book = setlist.fill_book!
      assert_free_book(setlist, book)

      book.upgrade!
      setlist.fill_book!
      assert_upgraded_book(setlist, book)
    end
  end

  test "nothing found makes no book" do
    setlist = Setlist.create!
    setlist.songs.create!(query: "Unknown", position: 1, status: "missing")
    assert_no_difference("Songbook.count") { assert_nil setlist.fill_book! }
  end

  test "the list goes with its book" do
    setlist = found_setlist(2)
    setlist.fill_book!.destroy!
    assert_not Setlist.exists?(setlist.id)
    assert_equal 0, SetlistSong.count
  end

  test "only old lists that never became a book are purged" do
    old = found_setlist(2)
    built = found_setlist(2)
    built.fill_book!
    recent = found_setlist(2)
    Setlist.where(id: [ old, built ]).update_all(created_at: 31.days.ago)
    assert_equal 1, Setlist.purge_unbuilt!
    assert_equal [ built, recent ].map(&:id).sort, Setlist.ids.sort
  end

  private

  def found_setlist(size)
    Setlist.create!.tap do |setlist|
      1.upto(size) { |n| setlist.songs.create!(query: "Song #{n}", title: "Song #{n}", lyrics: "Line", position: n, status: "pasted") }
    end
  end

  def titles(book) = book.reload.entries.map { |entry| entry.lyric.title }

  def assert_free_book(setlist, book)
    assert_equal [ 1, *3..11 ].map { |n| "Song #{n}" }, titles(book)
    assert_equal 2, setlist.waiting_count
    assert_no_difference([ "Songbook.count", "Lyric.count" ]) { setlist.fill_book! }
  end

  def assert_upgraded_book(setlist, book)
    assert_equal [ 1, *3..13 ].map { |n| "Song #{n}" }, titles(book)
    assert_equal 0, setlist.waiting_count
    assert_equal 0, setlist.songs.waiting.count
  end
end
