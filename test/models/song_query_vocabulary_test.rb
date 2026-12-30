require "test_helper"

class SongQueryVocabularyTest < ActiveSupport::TestCase
  test "a sourced print teaches title and artist spellings after the index refreshes" do
    assert_not_includes requests("Midnight Silvre"), "midnight silver"

    print_edited_song

    assert_not_includes requests("Midnight Silvre"), "midnight silver"
    travel 11.minutes do
      assert_equal "midnight silver", requests("Midnight Silvre").second
      assert_equal "ocean lanterns", requests("Ocean Lantrens").second
      assert_equal "midnight silver", requests("Midnightsilver").second
      assert_private_words_ignored
    end
  end

  test "unverified songs and submitted feedback never supply spellings" do
    Song.create!(source_id: 53, title: "Amour Plastique", artist: "Videoclub")
    Feedback.create!(surface: "search_miss", query: "Morning Glory")

    assert_not_includes requests("Amour plsatique"), "amour plastique"
    assert_not_includes requests("Morning Glroy"), "morning glory"
  end

  test "a typo needs supporting words from the same song" do
    Song.create!(source_id: 1, title: "Solar Wind", artist: "Mira", last_verified_at: Time.current)
    Song.create!(source_id: 2, title: "Ocean Waves", artist: "Aria", last_verified_at: Time.current)

    assert_not_includes requests("Solar Wvaes"), "solar waves"
    assert_not_includes requests("Windmira"), "wind mira"
    assert_equal [ "wvaes" ], requests("Wvaes")
    assert_equal "ocean waves", requests("Ocean Wvaes").second
  end

  test "a direct match needs no spelling index query" do
    result = LrcLibResult.from_api({ "id" => 42, "trackName" => "Solar Wind", "artistName" => "Mira" })
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [ result ] }
    search = SongSearch.new(query: "Solar Wind")

    assert_no_queries { assert search.perform(client: client) }
    assert_equal [ result ], search.results
  end

  test "older verified spellings survive thousands of newer songs and a common anchor" do
    Song.create!(source_id: 1, title: "Harbor Light", artist: "Ember", last_verified_at: 1.day.ago)
    songs = 5_001.times.map do |i|
      { source_id: i + 2, title: "Light Number #{i}", artist: "Nova", last_verified_at: Time.current }
    end
    Song.insert_all!(songs)

    assert_equal "harbor light", requests("Harobr Light").second
    assert_equal "harbor light ember", requests("Harborlight Ember").second
  end

  test "an unrelated exact spelling cannot hide a correction supported by another word" do
    Song.create!(source_id: 1, title: "Silver Rain", artist: "Nova", last_verified_at: Time.current)
    Song.create!(source_id: 2, title: "Winter Rain", artist: "Nova", last_verified_at: Time.current)
    Song.create!(source_id: 3, title: "River", artist: "Silvre", last_verified_at: Time.current)

    assert_equal "silver rain", requests("Silvre Rain").second
    assert_not_includes requests("Silvre River"), "silver river"
  end

  test "a spacing correction accepts part of the performer's name but not another performer" do
    Song.create!(source_id: 1, title: "deja vu", artist: "Olivia Rodrigo", last_verified_at: Time.current)
    query = SongQuery.new("dejavu olivia")

    assert_equal "deja vu olivia", requests("dejavu olivia").second
    assert query.accepts?([ result("deja vu", "Olivia Rodrigo") ])
    assert_not query.accepts?([ result("deja vu", "Another Singer") ])
    assert_not query.accepts?([ result("deja", "Olivia Rodrigo") ])
  end

  private

  def result(title, artist)
    LrcLibResult.from_api("id" => 1, "trackName" => title, "artistName" => artist)
  end

  def requests(query)
    SongQuery.new(query).attempts.filter_map { |attempt| attempt.params[:q] }
  end

  def source_result
    LrcLibResult.from_api({
      "id" => 42, "trackName" => "Midnight Silver", "artistName" => "Ocean Lanterns",
      "albumName" => "Album Secret", "plainLyrics" => "Private verse"
    })
  end

  def print_edited_song
    source = source_result
    creation = LyricPageCreation.new(
      catalog_token: SongCatalogToken.issue(source),
      attributes: { title: "Edited Title", artist: "Local Band", lyrics: "Private verse" }
    )
    assert creation.save
  end

  def assert_private_words_ignored
    assert_not_includes requests("Album Secrte"), "album secret"
    assert_not_includes requests("Edited Tilte"), "edited title"
    assert_not_includes requests("Local Bnad"), "local band"
    assert_not_includes requests("Private Vesre"), "private verse"
  end
end
