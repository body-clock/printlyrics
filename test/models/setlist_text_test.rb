require "test_helper"

class SetlistTextTest < ActiveSupport::TestCase
  test "numbering, bullets, headings, blank lines and repeats are cleaned away" do
    list = "Set one:\n1. Hallelujah\n2) Stand by Me - Ben E. King\n\n- Amazing Grace\n• Jolene\r\nhallelujah\n"
    assert_equal [ "Hallelujah", "Stand by Me - Ben E. King", "Amazing Grace", "Jolene" ], songs(list)
  end

  test "a title that starts with a number keeps it" do
    assert_equal [ "7 Years", "99 Problems", "1999" ], songs("7 Years\n99 Problems\n1999")
  end

  test "spreadsheet rows keep the title and artist" do
    assert_equal [ "Jolene - Dolly Parton", "Creep - Radiohead" ],
      songs("1\tJolene\tDolly Parton\t2:41\n2\tCreep\tRadiohead\t3:56")
  end

  test "a list needs two songs and stops at one hundred" do
    assert_equal :too_few, error_for("Only one")
    assert_equal :too_many, error_for((1..101).map { |n| "Tune #{n}" }.join("\n"))
    assert_equal :too_many, error_for("a" * (SetlistText::MAX_CHARACTERS + 1))
    assert_no_difference("Setlist.count") { assert_not SetlistText.new(list: "").save }
  end

  test "saving keeps the visitor's order" do
    setlist = SetlistText.new(list: "Second\nFirst").save
    assert_equal [ [ 1, "Second" ], [ 2, "First" ] ], setlist.songs.pluck(:position, :query)
    assert_equal 2, setlist.songs.pending.count
  end

  private

  def songs(list) = SetlistText.new(list:).songs

  def error_for(list)
    text = SetlistText.new(list:)
    assert_not text.save
    text.errors.details[:list].sole[:error]
  end
end
