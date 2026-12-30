require "test_helper"

class SearchMissesTest < ActionDispatch::IntegrationTest
  test "each empty submission records one miss even when LRCLIB answers from cache" do
    client = cached_empty_source

    assert_no_difference [ "Lyric.count", "Song.count", "Feedback.count" ] do
      with_lrc_lib_client(client) { 2.times { submit_empty_search } }
    end

    miss = SearchMiss.last
    assert_cached_attempts(miss)
    assert_not miss.deadline_reached
    assert_not miss.in_songbook
    assert_equal 0, miss.visit_sheet_count
  end

  test "records rejected candidates and songbook context without saving lyrics or share tokens" do
    sheet = generate_sheet
    book = Songbook.start_with(sheet)
    client = unrelated_result_client

    with_lrc_lib_client(client) do
      post search_lyrics_path, params: { query: "Lost Tune by Missing Singer", songbook: book.token }
    end

    miss = SearchMiss.sole
    assert_rejected_attempt(miss)
    assert_title_retry(book)
    assert_private_context(miss, sheet, book)
  end

  test "a misspelled miss offers the verified song to load and is still recorded" do
    Song.create!(source_id: 77, title: "Harbor Lanterns", artist: "Mira Vale", last_verified_at: Time.current)

    assert_difference "SearchMiss.count", 1 do
      with_lrc_lib_client(cached_empty_source) { post search_lyrics_path, params: { query: "Harbr Lantrens" } }
    end

    assert_select "form[action='#{select_lyrics_path}'] input[name=result_id][value='77']", count: 1
    assert_select "[data-analytics-response='Song Search Missed']", count: 1
    assert_not_includes SearchMiss.last.to_json, "Mira Vale"
  end

  private

  def cached_empty_source
    stubs = Faraday::Adapter::Test::Stubs.new
    @calls = 0
    stubs.get("/api/search") do
      @calls += 1
      [ 200, { "Content-Type" => "application/json" }, "[]" ]
    end
    connection = Faraday.new { |builder| builder.adapter(:test, stubs) }
    LrcLibClient.new(connection: connection, cache: ActiveSupport::Cache::MemoryStore.new)
  end

  def submit_empty_search
    assert_difference "SearchMiss.count", 1 do
      post search_lyrics_path, params: { query: "  Three Little Witches  " }
    end
    assert_response :success
    assert_select "[data-analytics-response='Song Search Missed']", count: 1
    assert_select "input[name='lyric[title]'][value='Three Little Witches']"
  end

  def assert_cached_attempts(miss)
    assert_equal "Three Little Witches", miss.query
    assert_equal "no_candidates", miss.reason
    assert_operator @calls, :>, 1
    assert_equal @calls, miss.attempts.size
    assert_equal "three little witches", miss.attempts.first.dig("params", "q")
  end

  def unrelated_result_client
    result = LrcLibResult.from_api("id" => 1, "trackName" => "Unrelated", "artistName" => "Someone",
      "plainLyrics" => "Private lyric text")
    client = Object.new
    client.define_singleton_method(:search_by_fields) { |**| [ result ] }
    client.define_singleton_method(:search) { |*, **| [] }
    client
  end

  def assert_rejected_attempt(miss)
    assert_equal "rejected", miss.reason
    assert_equal "title_artist_separator", miss.query_shape
    attempt = miss.attempts.first
    assert_equal "fields", attempt["kind"]
    assert_equal "missing singer", attempt.dig("params", "artist_name")
    assert_equal 1, attempt["candidates"]
    assert_equal({ "no_overlap" => 1 }, attempt["rejections"])
  end

  def assert_title_retry(book)
    assert_select ".search-miss form[action='#{search_lyrics_path}'][method='post']" do
      assert_select "input[name=query][value='Lost Tune']"
      assert_select "input[name=songbook][value='#{book.token}']"
    end
  end

  def assert_private_context(miss, sheet, book)
    assert miss.in_songbook
    assert_equal 1, miss.visit_sheet_count
    [ sheet.token, book.token, "Private lyric text", "Unrelated", "Someone" ].each { |text| assert_not_includes miss.to_json, text }
  end
end

class SearchMissExclusionsTest < ActionDispatch::IntegrationTest
  test "validation, recovered searches and outages are not misses" do
    client = intermittent_client

    assert_no_difference "SearchMiss.count" do
      with_lrc_lib_client(client) do
        submit_invalid_queries
        check_recovery_and_outage
      end
    end
  end

  private

  def intermittent_client
    client = Object.new
    result = LrcLibResult.from_api("id" => 1, "trackName" => "The Kiss", "artistName" => "Judee Sill")
    client.define_singleton_method(:search) do |words, **|
      raise LrcLibClient::ServiceError if words == "offline"
      words == "kiss" ? [ result ] : []
    end
    client
  end

  def submit_invalid_queries
    [ " ", "a" * 201 ].each do |query|
      post search_lyrics_path, params: { query: query }
      assert_response :unprocessable_content
    end
  end

  def check_recovery_and_outage
    post search_lyrics_path, params: { query: "The Kiss" }
    assert_response :success
    assert_select "form[action='#{select_lyrics_path}']"
    post search_lyrics_path, params: { query: "offline" }
    assert_response :service_unavailable
  end
end
