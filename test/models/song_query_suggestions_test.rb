require "test_helper"

class SongQuerySuggestionsTest < ActiveSupport::TestCase
  SONGS = [
    [ "Superstition", "Stevie Wonder" ], [ "Careless Whisper", "George Michael" ], [ "Barracuda", "Heart" ],
    [ "Oh Holy Night", "Mariah Carey" ], [ "Beautiful Things", "Benson Boone" ], [ "IDGAF", "Dua Lipa" ],
    [ "Until I Found You", "Stephen Sanchez" ], [ "Guantanamera", "Zucchero" ], [ "Carrie", "Europe" ],
    [ "Chosen", "Maneskin" ], [ "10 Years", "Daughter" ]
  ].freeze

  setup do
    SONGS.each.with_index(1) do |(title, artist), id|
      Song.create!(source_id: id, title:, artist:, last_verified_at: Time.current)
    end
  end

  test "recovers typos, swaps, dropped letters and stray spaces" do
    { "Supertition" => "Superstition", "uantanamera" => "Guantanamera", "Cateless whispers" => "Careless Whisper",
      "Un till i found you" => "Until I Found You" }.each { |query, title| assert_equal [ title ], titles(query), query }
  end

  test "a rougher spelling or unfinished word needs an exact word beside it" do
    { "baraccuda heart" => "Barracuda", "oh holy nithgt" => "Oh Holy Night", "idgaf duo lipa" => "IDGAF",
      "beautiful things ben" => "Beautiful Things" }.each { |query, title| assert_equal [ title ], titles(query), query }

    [ "baraccuda", "nithgt", "beautful thngs ben", "superst" ].each { |query| assert_empty titles(query), query }
  end

  test "every word must be accounted for, and one must name the title" do
    [ "superstition quixby", "car rides", "choces", "stevie wondr", "11 years" ].each do |query|
      assert_empty titles(query), query
    end
  end

  test "a pasted sentence is not compared" do
    assert_empty titles("careless whisper careless whisper careless whisper careless whisper whispr")
  end

  test "the closest spelling comes first, then the song printed most" do
    Song.create!(source_id: 50, title: "Superstition", artist: "Cover Band", print_page_count: 9, last_verified_at: Time.current)
    Song.create!(source_id: 51, title: "Supertition", artist: "Exact", last_verified_at: Time.current)

    assert_equal [ "Exact", "Cover Band", "Stevie Wonder" ], suggestions("Supertition").map(&:artist)
  end

  test "songs that were never verified are not suggested" do
    Song.create!(source_id: 60, title: "Moonlit Harbor", artist: "Mira")

    assert_empty titles("Moonlit Harbr")
  end

  private

  def suggestions(query) = SongQuery.new(query).suggestions
  def titles(query) = suggestions(query).map(&:title)
end
