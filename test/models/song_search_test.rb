require "test_helper"

class SongSearchTestCase < ActiveSupport::TestCase
  private

  def client_recording(calls, &responder)
    Object.new.tap do |client|
      client.define_singleton_method(:search) do |query, **|
        calls << query
        responder.call(query)
      end
    end
  end

  def row(id: 1, title:, artist: "Somebody", album: "Some Album")
    LrcLibResult.new(
      id:, title:, artist:, album:,
      duration: 214.0,
      plain_lyrics: "A printable line",
      synced_lyrics: nil,
      instrumental: false
    )
  end

  def timeout_client(timeouts)
    client = Object.new
    client.define_singleton_method(:search) do |_, **options|
      timeouts << options.fetch(:timeout)
      []
    end
    client
  end
end

class SongSearchTest < SongSearchTestCase
  test "blank query uses the localized validation message" do
    search = SongSearch.new(query: "")

    assert_not search.valid?
    assert_equal I18n.t("activemodel.errors.models.song_search.attributes.query.blank"),
      search.errors.first.message
  end

  test "long query uses the localized validation message" do
    search = SongSearch.new(query: "a" * 201)

    assert_not search.valid?
    assert_equal I18n.t("activemodel.errors.models.song_search.attributes.query.too_long"),
      search.errors.first.message
  end

  test "source failures propagate for callers to translate" do
    client = Object.new
    client.define_singleton_method(:search) { |_, **| raise LrcLibClient::ServiceError }
    search = SongSearch.new(query: "a song")

    assert_raises(LrcLibClient::ServiceError) { search.perform(client: client) }
  end

  test "empty reports a completed search with no matches" do
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [] }
    search = SongSearch.new(query: "a song nobody wrote")

    assert search.perform(client: client)
    assert search.empty?
  end

  test "stops at the visitor's own words when they answer" do
    result = row(title: "The Kiss", artist: "Judee Sill")
    calls = []

    search = SongSearch.new(query: "judee sill the kiss")
    assert search.perform(client: client_recording(calls) { |_| [ result ] })

    assert_equal [ "judee sill the kiss" ], calls
    assert_equal [ result ], search.results
  end

  test "broadens only after the visitor's own words find nothing" do
    result = row(title: "Battle Belongs", artist: "Phil Wickham")
    calls = []
    responder = ->(query) { query == "battle belongs phil wickham" ? [ result ] : [] }

    search = SongSearch.new(query: "Battle Belongs for Phil Wickham")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ "battle belongs for phil wickham", "battle belongs phil wickham" ], calls
    assert_equal [ result ], search.results
  end

  test "ranks every source row before taking the five it shows" do
    wanted = row(id: 7, title: "Battle Belongs", artist: "Phil Wickham")
    near_misses = (1..5).map do |id|
      row(id: id, title: "Battle Belongs - Live #{id}", artist: "Phil Wickham")
    end
    client = Object.new
    client.define_singleton_method(:search) { |_, **| near_misses + [ wanted ] }

    search = SongSearch.new(query: "Battle Belongs Phil Wickham")
    assert search.perform(client: client)

    assert_equal wanted, search.results.first
    assert_equal SongSearch::RESULT_LIMIT, search.results.size
  end

  test "recovers a mistyped title from a broader attempt" do
    wanted = row(title: "Rikki Don't Lose That Number", artist: "Steely Dan")
    decoy = row(title: "Rikki", artist: "Somebody Else")
    calls = []
    responder = ->(query) { query == "rikki dont" ? [ decoy, wanted ] : [] }

    search = SongSearch.new(query: "rikki dont loose thtat number")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ wanted ], search.results
  end
end

class SongSearchDiagnosticsTest < SongSearchTestCase
  test "counts the reasons per attempt against the full query, even on broader searches" do
    rows = [ row(title: "Three Little Birds"), row(title: "Three"), row(title: "Elsewhere"), row(title: "Far Away") ]
    search = SongSearch.new(query: "Three Little Witches")
    search.perform(client: client_recording([]) { |q| q == "three" ? rows : [] })

    assert search.empty?
    assert_not search.attempts.first.key?(:rejections)
    assert_equal [ { one_term_short: 1, partial_overlap: 1, no_overlap: 2 } ], search.attempts.filter_map { |a| a[:rejections] }
  end

  test "strict requirements are distinct from ordinary word coverage" do
    { "the" => [ "The", :insufficient_terms ], "9 to 5" => [ "5 to 9", :ordered_title ],
      "Highway 42" => [ "Highway 43", :required_term ] }.each do |query, (title, reason)|
      search = SongSearch.new(query: query)
      search.perform(client: client_recording([]) { [ row(title: title) ] })

      assert search.empty?
      assert_equal({ reason => 1 }, search.attempts.first[:rejections])
    end
  end

  test "a short word one edit away is a diagnostic, not a relaxed match" do
    search = SongSearch.new(query: "Red Sly")
    search.perform(client: client_recording([]) { [ row(title: "Red Sky"), row(title: "Red Sun") ] })

    assert search.empty?
    assert_equal({ short_typo: 1, one_term_short: 1 }, search.attempts.first[:rejections])
  end
end

class SongSearchBudgetTest < SongSearchTestCase
  test "stops climbing the ladder once the budget is spent" do
    calls = []
    ticks = [ 0.0, SongSearch::DEADLINE_SECONDS ]
    clock = -> { ticks.shift || SongSearch::DEADLINE_SECONDS }

    search = SongSearch.new(query: "three little witches")
    assert search.perform(client: client_recording(calls) { |_| [] }, clock: clock)

    assert_equal 1, calls.size
    assert search.deadline_reached
    assert_equal 1, search.attempts.size
    assert_equal 5000, search.elapsed_ms
  end

  test "bounds each attempt by the time the ladder has left" do
    timeouts = []
    ticks = [ 0.0, 0.0, 2.0 ]
    clock = -> { ticks.shift || 2.0 }
    client = timeout_client(timeouts)

    search = SongSearch.new(query: "three little witches")
    assert search.perform(client: client, clock: clock)

    assert_equal [ SongSearch::DEADLINE_SECONDS, 3.0 ], timeouts.first(2)
    assert timeouts.all? { |timeout| timeout.positive? && timeout <= SongSearch::DEADLINE_SECONDS }
  end

  test "lets the client retry a busy source within the ladder's budget" do
    calls = []
    client = options_client(calls)

    search = SongSearch.new(query: "the kiss")
    assert search.perform(client: client)

    query, options = calls.first
    assert_equal "the kiss", query
    assert_equal true, options[:retries]
    assert_operator options[:timeout], :>, 0
  end

  test "climbs the whole ladder while the budget lasts" do
    calls = []

    search = SongSearch.new(query: "three little witches")
    assert search.perform(client: client_recording(calls) { |_| [] }, clock: -> { 0.0 })

    assert_equal 10, calls.size
  end

  private

  def options_client(calls)
    client = Object.new
    client.define_singleton_method(:search) do |query, **options|
      calls << [ query, options ]
      []
    end
    client
  end
end

class SongSearchFallbackTest < SongSearchTestCase
  test "recovers a compound title from a joined attempt" do
    wanted = row(title: "Margaritaville", artist: "Jimmy Buffett")
    calls = []
    responder = ->(query) { query == "margaritaville" ? [ wanted ] : [] }

    search = SongSearch.new(query: "Margarita Ville")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ wanted ], search.results
  end

  test "recovers a record from a word the earlier ladder never asked alone" do
    wanted = row(title: "One of Us", artist: "Joan Osborne")
    calls = []
    responder = ->(query) { query == "osborne" ? [ wanted ] : [] }

    search = SongSearch.new(query: "One of us Joanne Osborne")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ wanted ], search.results
  end

  test "recovers a record by dropping the word the source cannot match" do
    wanted = row(title: "Light On In The Kitchen", artist: "Ashley McBryde")
    calls = []
    responder = ->(query) { query == "ashley kitchen light" ? [ wanted ] : [] }

    search = SongSearch.new(query: "ashley mcbride kitchen light on")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ wanted ], search.results
  end
end

class SongSearchOutageTest < SongSearchTestCase
  test "a failed attempt with no match stays an outage" do
    responder = lambda do |query|
      raise LrcLibClient::ServiceError if query == "ashley mcbride"

      []
    end

    search = SongSearch.new(query: "ashley mcbride kitchen light on")

    assert_raises(LrcLibClient::ServiceError) do
      search.perform(client: client_recording([], &responder))
    end
  end

  test "a rate limit stops the ladder instead of asking every attempt" do
    calls = []
    error = LrcLibClient::ServiceError.new("busy", endpoint: "/api/search", status: 429)
    responder = ->(_query) { raise error }

    search = SongSearch.new(query: "ashley mcbride kitchen light on")
    assert_raises(LrcLibClient::ServiceError) do
      search.perform(client: client_recording(calls, &responder))
    end

    assert_equal [ "ashley mcbride kitchen light on" ], calls
  end

  test "an overload refusal stops the ladder instead of asking every attempt" do
    calls = []
    error = LrcLibClient::ServiceError.new("overloaded", endpoint: "/api/search", status: 503)
    responder = ->(_query) { raise error }

    search = SongSearch.new(query: "ashley mcbride kitchen light on")
    assert_raises(LrcLibClient::ServiceError) do
      search.perform(client: client_recording(calls, &responder))
    end

    assert_equal [ "ashley mcbride kitchen light on" ], calls
  end

  test "gives a late attempt a usable timeout rather than a sliver" do
    timeouts = []
    ticks = [ 0.0, 0.0, 4.6 ]
    clock = -> { ticks.shift || 4.6 }
    client = timeout_client(timeouts)

    search = SongSearch.new(query: "three little witches")
    assert search.perform(client: client, clock: clock)

    assert_equal [ SongSearch::DEADLINE_SECONDS, SongSearch::MIN_ATTEMPT_SECONDS ], timeouts.first(2)
  end

  test "a busy first attempt does not hide a later match" do
    wanted = row(title: "One of Us", artist: "Joan Osborne")
    calls = []
    responder = lambda do |query|
      raise LrcLibClient::ServiceError if query == "one of us joanne osborne"

      query == "osborne" ? [ wanted ] : []
    end

    search = SongSearch.new(query: "One of us Joanne Osborne")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ wanted ], search.results
    assert_includes calls, "osborne"
  end

  test "a busy broad attempt does not hide a later match" do
    wanted = row(title: "Light On In The Kitchen", artist: "Ashley McBryde")
    calls = []
    responder = lambda do |query|
      raise LrcLibClient::ServiceError if query == "ashley mcbride"

      query == "ashley kitchen light" ? [ wanted ] : []
    end

    search = SongSearch.new(query: "ashley mcbride kitchen light on")
    assert search.perform(client: client_recording(calls, &responder))

    assert_equal [ wanted ], search.results
    assert_includes calls, "ashley kitchen light"
  end
end

class SongSearchRelevanceTest < SongSearchTestCase
  test "a supported accent match stops at the original request and keeps the source spelling" do
    wanted = row(title: "Blue Moon", artist: "Ana Sol")
    decoy = row(title: "Blue Moon", artist: "Someone", album: "Sol")
    calls = []
    search = SongSearch.new(query: "Moon Sól")

    assert search.perform(client: client_recording(calls) { [ decoy, wanted ] })

    assert_equal [ "moon sól" ], calls
    assert_equal [ wanted ], search.results
    assert_equal "Ana Sol", search.results.first.artist
  end

  test "an attempt that matches a different song stays a miss" do
    decoy = row(title: "Three Little Birds", artist: "Bob Marley")
    calls = []
    responder = ->(query) { [ "three little", "three" ].include?(query) ? [ decoy ] : [] }

    search = SongSearch.new(query: "three little witches")
    assert search.perform(client: client_recording(calls, &responder))

    assert search.empty?
    assert_includes calls, "three little"
  end

  test "a source match that lacks the visitor's words is not shown" do
    wrong = row(title: "Mighty God, Father, Friend", artist: "Ghost Ship")
    calls = []

    search = SongSearch.new(query: "God Never Gave Up on Me")
    assert search.perform(client: client_recording(calls) { |_| [ wrong ] })

    assert search.empty?
  end

  test "asks separated fields when the visitor split the title and artist" do
    result = row(title: "Battle Belongs", artist: "Phil Wickham")
    fields = []

    client = field_client(fields, result)

    search = SongSearch.new(query: "Battle Belongs by Phil Wickham")
    assert search.perform(client: client)

    assert_equal [ [ "battle belongs", "phil wickham" ] ], fields
    assert_equal [ result ], search.results
  end

  test "a phrase of common words must match the whole title in order" do
    wanted = row(title: "Is This It", artist: "The Strokes")
    wrong_order = row(title: "This Is It", artist: "Michael Jackson")
    album_match = row(title: "Hard to Explain", artist: "The Strokes", album: "Is This It")

    search = SongSearch.new(query: "Is this it?")
    assert search.perform(client: client_recording([]) { [ wrong_order, album_match, wanted ] })

    assert_equal [ wanted ], search.results
  end

  private

  def field_client(fields, result)
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [] }
    client.define_singleton_method(:search_by_fields) do |track_name:, artist_name:, **|
      fields << [ track_name, artist_name ]
      [ result ]
    end
    client
  end
end

class SongSearchCloseMatchTest < SongSearchTestCase
  test "a title typed in full is offered when the rest of the query is wrong" do
    wanted = row(id: 2, title: "Winter Road", artist: "Harbor Lane")
    repeat = row(id: 3, title: "winter road", artist: "Harbor Lane", album: "Another Album")
    longer = row(id: 4, title: "Winter Road Home", artist: "Harbor Lane")
    search = SongSearch.new(query: "winter road quixby plomar")
    search.perform(client: client_recording([]) { |q| q == "winter road" ? [ longer, wanted, repeat ] : [] })

    assert search.empty?
    assert_equal [ wanted ], search.close_matches
  end

  test "a title that is a small part of the query needs its artist" do
    title_only = row(id: 1, title: "Winter Road", artist: "Someone")
    credited = row(id: 2, title: "Winter Road", artist: "Harbor Lane")
    search = SongSearch.new(query: "winter road quixby plomar vextil harbor")
    search.perform(client: client_recording([]) { [ title_only, credited ] })

    assert search.empty?
    assert_equal [ credited ], search.close_matches
  end

  test "a one-word title needs its artist, even with the name run together" do
    unknown = row(id: 1, title: "Lantern", artist: "Someone")
    self_named = row(id: 2, title: "Lantern", artist: "Lantern")
    credited = row(id: 3, title: "Lantern", artist: "Harbor Lane")
    [ "lantern harborlane", "lantern quixby plomar harbor" ].each do |query|
      search = SongSearch.new(query: query)
      search.perform(client: client_recording([]) { [ unknown, self_named, credited ] })

      assert search.empty?
      assert_equal [ credited ], search.close_matches
    end
  end

  test "an answered search and a reordered phrase of common words have none" do
    exact = row(title: "Winter Road", artist: "Harbor Lane")
    search = SongSearch.new(query: "winter road")
    search.perform(client: client_recording([]) { [ exact ] })
    assert_empty search.close_matches

    search = SongSearch.new(query: "Is this it?")
    search.perform(client: client_recording([]) { [ row(title: "This Is It") ] })
    assert_empty search.close_matches
  end
end

class SongSearchSuggestionTest < SongSearchTestCase
  setup { Song.create!(source_id: 7, title: "Harbor Lanterns", artist: "Mira Vale", album: "Tides", duration_seconds: 200, last_verified_at: Time.current) }

  test "a misspelled title the source cannot match offers the verified song by its source id" do
    search = SongSearch.new(query: "Harbr Lantrens")
    search.perform(client: client_recording([]) { [] })

    assert search.empty?
    suggestion = search.close_matches.sole
    assert_equal [ 7, "Harbor Lanterns", "Mira Vale", "Tides", 200.0 ],
      [ suggestion.id, suggestion.title, suggestion.artist, suggestion.album, suggestion.duration ]
  end

  test "suggestions lead the source's close matches without repeating a recording" do
    Song.create!(source_id: 8, title: "Winter Road", artist: "Quixley", last_verified_at: Time.current)
    rows = [ row(id: 1, title: "Winter Road", artist: "Harbor Lane"), row(id: 2, title: "winter road", artist: "Quixley") ]
    search = SongSearch.new(query: "winter road quxlee")
    search.perform(client: client_recording([]) { rows })

    assert search.empty?
    assert_equal [ 8, 1 ], search.close_matches.map(&:id)
  end

  test "an answered search has no suggestions" do
    search = SongSearch.new(query: "Harbor Lanterns")
    search.perform(client: client_recording([]) { [ row(title: "Harbor Lanterns") ] })

    assert_no_queries { assert_empty search.close_matches }
  end
end

class SongSearchSpellingTest < SongSearchTestCase
  SPELLING_EXAMPLES = [
    [ "Amour plsatique", "amour plastique", "Amour plastique", "Videoclub" ],
    [ "Stick togetther", "stick together", "Stick Together", "John Mark Nelson" ],
    [ "Elpaso city", "el paso city", "El Paso City", "Marty Robbins" ],
    [ "Videophone", "video phone", "Video Phone", "Beyoncé" ],
    [ "Babycomback Player", "baby come back player", "Baby Come Back", "Player" ],
    [ "Lost and Found by Revivialists", "lost and found revivalists", "Lost and Found", "The Revivalists" ],
    [ "Colours of the Wind", "colors of the wind", "Colors of the Wind", "Vanessa Williams" ],
    [ "Itts a heartache", "its a heartache", "It's a Heartache", "Bonnie Tyler" ],
    [ "Obssesed Olivia Rodrigo", "obsessed olivia rodrigo", "obsessed", "Olivia Rodrigo" ],
    [ "Gratefull Heart", "grateful heart", "Grateful Heart", "ManifestMusic.Studio" ],
    [ "Pop! Illlt", "pop illit", "Pop", "ILLIT" ],
    [ "Wedding Song by Paul Stokey", "wedding song paul stookey", "The Wedding Song", "Paul Stookey" ],
    [ "Texa Hold'em", "texas hold 'em", "Texas Hold 'Em", "Beyoncé" ],
    [ "A Living Prayer Allison Kraus", "a living prayer alison krauss", "A Living Prayer", "Alison Krauss" ]
  ].freeze

  test "a complete title with a missing space or short typo needs no extra request" do
    wanted = row(title: "Red Sky in the Morning")
    decoy = row(title: "Red Sky in the Evening")

    [ "red sky inthe morning", "red syk in the morning" ].each do |query|
      search = SongSearch.new(query: query)
      calls = []
      assert search.perform(client: client_recording(calls) { [ decoy, wanted ] })

      assert_equal [ query ], calls
      assert_equal [ wanted ], search.results
    end
  end

  test "recovers spelling and spacing misses before single-word searches" do
    SPELLING_EXAMPLES.each_with_index do |(_, _, title, artist), index|
      Song.create!(source_id: index + 1, title: title, artist: artist, last_verified_at: Time.current)
    end

    SPELLING_EXAMPLES.each do |query, request, title, artist|
      assert_spelling_recovered(query, request, title, artist)
    end
  end

  test "retries a number word as a digit without accepting another number" do
    wanted = row(title: "7 Years", artist: "Lukas Graham")
    other = row(title: "8 Years", artist: "Lukas Graham")
    calls = []
    client = client_recording(calls) { |words| words == "7 lucas graham" ? [ other, wanted ] : [] }

    search = SongSearch.new(query: "Seven Lucas Graham")
    assert search.perform(client: client)

    assert_equal [ wanted ], search.results
    assert_equal [ "seven lucas graham", "7 lucas graham" ], calls
  end

  test "tries a full phrase minus one word while the budget still allows it" do
    wanted = row(title: "Never Grow Up", artist: "Taylor Swift")
    calls = []
    client = client_recording(calls) { |words| words == "never grow up swift" ? [ wanted ] : [] }

    search = SongSearch.new(query: "Never grow up Tayor Swift")
    assert search.perform(client: client, clock: -> { calls.size.to_f })

    assert_equal [ wanted ], search.results
  end

  private

  def assert_spelling_recovered(query, request, title, artist)
    wanted = row(title: title, artist: artist)
    calls = []
    client = client_recording(calls) { |words| words == request ? [ wanted ] : [] }
    client.define_singleton_method(:search_by_fields) { |**| [] }

    search = SongSearch.new(query: query)
    assert search.perform(client: client)
    assert_equal [ wanted ], search.results, query
    assert_equal request, calls.second, query
  end
end
