require "test_helper"

class SongQueryVocabularyTest < ActiveSupport::TestCase
  test "a sourced print teaches title and artist spellings after the index refreshes" do
    assert_not_includes requests("Midnight Silvre"), "midnight silver"

    source = LrcLibResult.from_api({
      "id" => 42, "trackName" => "Midnight Silver", "artistName" => "Ocean Lanterns",
      "albumName" => "Album Secret", "plainLyrics" => "Private verse"
    })
    creation = LyricPageCreation.new(
      catalog_token: SongCatalogToken.issue(source),
      attributes: { title: "Edited Title", artist: "Local Band", lyrics: "Private verse" }
    )
    assert creation.save

    assert_not_includes requests("Midnight Silvre"), "midnight silver"
    travel 11.minutes do
      assert_equal "midnight silver", requests("Midnight Silvre").second
      assert_equal "ocean lanterns", requests("Ocean Lantrens").second
      assert_equal "midnight silver", requests("Midnightsilver").second
      assert_not_includes requests("Album Secrte"), "album secret"
      assert_not_includes requests("Edited Tilte"), "edited title"
      assert_not_includes requests("Local Bnad"), "local band"
      assert_not_includes requests("Private Vesre"), "private verse"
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

  private

  def requests(query)
    SongQuery.new(query).attempts.filter_map { |attempt| attempt.params[:q] }
  end
end
