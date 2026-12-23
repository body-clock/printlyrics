require "test_helper"

class SongbookCapacityTest < ActiveSupport::TestCase
  test "checkout changes only the allowance of books created while it is available" do
    older = Songbook.start_with(*sheets(9))
    newer = with_songbook_checkout do
      assert_equal 10, Songbook.new_book_limit
      assert_original_limit(older)
      Songbook.start_with(*sheets(10))
    end

    assert_equal 25, Songbook.new_book_limit
    assert_equal 10, newer.reload.song_limit
    assert_at_capacity(newer)
  end

  test "creating an oversized book in one step leaves no partial book" do
    lyrics = sheets(11)
    with_songbook_checkout do
      assert_no_difference [ "Songbook.count", "SongbookEntry.count" ] do
        assert_raises(Songbook::LimitReached) { Songbook.start_with(*lyrics) }
      end
    end
  end

  test "one upgrade keeps the book and its first hundred songs independently of checkout" do
    book = with_songbook_checkout { Songbook.start_with(*sheets(10)) }
    other_copy = Songbook.find(book.id)
    assert_not book.upgraded?
    assert book.upgrade!
    assert_not other_copy.upgrade!

    assert book.reload.upgraded?
    assert_equal 100, book.song_limit
    assert_not book.full?
    assert_nil book.expires_at
    fill_upgraded_book(book)
  end

  test "the visit offers only the newest sheets that fit in a new book" do
    session = {}
    visit = visit_with_twelve_sheets(session)

    with_songbook_checkout do
      assert_equal 10, visit.sheet_count
      assert_equal "sheet-2", visit.sheets.first
      visit.record_sheet("sheet-12")
    end

    assert_equal 10, Visit.new(session).sheet_count
    assert_equal "sheet-3", visit.sheets.first
    assert_equal "sheet-12", visit.sheets.last
  end

  test "a page opened just before checkout cannot put the upgraded book back on the expiry clock" do
    book = Songbook.start_with(*sheets(2))
    sheet = book.lyrics.first
    Songbook.find(book.id).upgrade!
    book.touch_retention!
    sheet.touch_retention!
    assert_nil book.reload.expires_at
    assert_nil sheet.reload.expires_at
  end

  private

  def sheets(count)
    count.times.map { |n| Lyric.create!(lyrics: "Line #{n}") }
  end

  def assert_original_limit(older)
    assert_equal 25, older.reload.song_limit
    sheets(16).each { |sheet| older.append!(sheet) }
    assert older.full?
    assert_raises(Songbook::LimitReached) { older.append!(sheets(1).first) }
  end

  def assert_at_capacity(newer)
    assert newer.full?
    extra = Lyric.create!(lyrics: "Another song")
    assert_raises(Songbook::LimitReached) { newer.append!(extra) }
    newer.remove!(newer.entries.first.lyric)
    assert_not newer.full?
    newer.append!(extra)
    assert newer.full?
  end

  def fill_upgraded_book(book)
    sheets(90).each { |sheet| book.append!(sheet) }
    assert book.full?
    assert_raises(Songbook::LimitReached) { book.append!(sheets(1).first) }
    assert_equal 100, book.lyrics.where(expires_at: nil).count
  end

  def visit_with_twelve_sheets(session)
    visit = Visit.new(session)
    12.times { |index| visit.record_sheet("sheet-#{index}") }
    visit
  end
end
