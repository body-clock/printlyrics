require "test_helper"

class LrcLibClientTestCase < ActiveSupport::TestCase
  private

  def connection_with
    stubs = Faraday::Adapter::Test::Stubs.new
    yield stubs
    Faraday.new(url: "https://lrclib.net") { |faraday| faraday.adapter(:test, stubs) }
  end

  def json_headers
    { "Content-Type" => "application/json" }
  end

  def result(
    id:,
    title:,
    artist: "Judee Sill",
    album: "Heart Food",
    duration: 214.0,
    plain_lyrics: "Love, rising from the mists",
    synced_lyrics: nil,
    instrumental: false
  )
    {
      id: id,
      trackName: title,
      artistName: artist,
      albumName: album,
      duration: duration,
      plainLyrics: plain_lyrics,
      syncedLyrics: synced_lyrics,
      instrumental: instrumental
    }
  end
end

class LrcLibClientTest < LrcLibClientTestCase
  test "search returns every unique result that contains lyrics" do
    rows = [
      result(id: 0, title: ""),
      result(id: 1, title: "The Kiss", album: "Judee Sill"),
      result(id: 2, title: "The Kiss", album: "Judee Sill"),
      result(id: 3, title: "The Kiss - Remastered", album: "Heart Food"),
      result(id: 4, title: "The Donor"),
      result(id: 5, title: "Jesus Was a Cross Maker"),
      result(id: 6, title: "Crayon Angels"),
      result(id: 7, title: "Lady-O"),
      result(id: 8, title: "Instrumental", instrumental: true),
      result(id: 9, title: "No Lyrics", plain_lyrics: nil, synced_lyrics: nil)
    ]
    connection = connection_with do |stub|
      stub.get("/api/search") do |env|
        assert_equal "judee sill", env.params["q"]
        [ 200, json_headers, JSON.generate(rows) ]
      end
    end

    results = LrcLibClient.new(connection: connection).search("judee sill")

    assert_equal 6, results.size
    assert_equal [ 1, 3, 4, 5, 6, 7 ], results.map(&:id)
  end

  test "search drops a record whose synced lyrics have no printable text" do
    rows = [ result(id: 9, title: "Timestamps Only", plain_lyrics: nil, synced_lyrics: "[00:01.00]\n[00:02.00]") ]
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 200, json_headers, JSON.generate(rows) ] }
    end

    assert_empty LrcLibClient.new(connection: connection).search("timestamps only")
  end

  test "find returns printable metadata and strips timestamps when only synced lyrics exist" do
    row = result(
      id: 42,
      title: "The Kiss",
      plain_lyrics: nil,
      synced_lyrics: "[00:01.00]Love, rising from the mists\n[00:03.20]Promise me this"
    )
    connection = connection_with do |stub|
      stub.get("/api/get/42") { [ 200, json_headers, JSON.generate(row) ] }
    end

    result = LrcLibClient.new(connection: connection).find(42)

    assert_equal "The Kiss", result.title
    assert_equal "Judee Sill", result.artist
    assert_equal "Love, rising from the mists\nPromise me this", result.lyrics
    assert_equal "https://lrclib.net/api/get/42", result.source_url
  end

  test "raises a not found error for a missing result" do
    connection = connection_with do |stub|
      stub.get("/api/get/404") { [ 404, json_headers, "{}" ] }
    end

    assert_raises(LrcLibClient::NotFoundError) do
      LrcLibClient.new(connection: connection).find(404)
    end
  end
end

class LrcLibRetryTest < LrcLibClientTestCase
  test "retries once when the source is busy and answers on the second try" do
    rows = [ result(id: 1, title: "The Kiss") ]
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        if calls == 1
          [ 503, json_headers.merge("Retry-After" => "1"), "{}" ]
        else
          [ 200, json_headers, JSON.generate(rows) ]
        end
      end
    end
    waits = []

    results = LrcLibClient.new(connection: connection, sleeper: ->(seconds) { waits << seconds }).search("the kiss")

    assert_equal [ 1 ], results.map(&:id)
    assert_equal [ 1.0 ], waits
  end

  test "waits no longer than the cap even when the source asks for more" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 429, json_headers.merge("Retry-After" => "30"), "{}" ] }
    end
    waits = []

    assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection, sleeper: ->(seconds) { waits << seconds }).search("the kiss")
    end

    assert_equal [ LrcLibClient::MAX_RETRY_WAIT, LrcLibClient::MAX_RETRY_WAIT ], waits
  end

  test "retries twice when the source is busy and answers on the third try" do
    rows = [ result(id: 1, title: "The Kiss") ]
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        if calls < 3
          [ 503, json_headers.merge("Retry-After" => "1"), "{}" ]
        else
          [ 200, json_headers, JSON.generate(rows) ]
        end
      end
    end
    waits = []

    results = LrcLibClient.new(connection: connection, sleeper: ->(seconds) { waits << seconds }).search("the kiss")

    assert_equal [ 1 ], results.map(&:id)
    assert_equal [ 1.0, 1.0 ], waits
  end

  test "reports the source's status and explanation when LRCLIB stays unavailable" do
    body = JSON.generate(
      name: "ServerOverloaded",
      message: "The server is busy, please retry in a moment",
      statusCode: 503
    )
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 503, json_headers, body ] }
    end
    waits = []

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection, sleeper: ->(seconds) { waits << seconds }).search("the kiss")
    end

    assert_equal 2, waits.size
    assert_equal "/api/search", error.endpoint
    assert_equal 503, error.status
    assert_equal 3, error.attempts
    assert_equal "ServerOverloaded: The server is busy, please retry in a moment", error.detail
    assert_match(/answered 503/, error.message)
    assert_match(/3 attempts/, error.message)
    refute_includes error.message, "the kiss"
  end

  test "a one-shot search does not retry a busy source" do
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        [ 503, json_headers, "{}" ]
      end
    end
    waits = []

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection, sleeper: ->(seconds) { waits << seconds })
        .search("the kiss", retries: false)
    end

    assert_equal 1, calls
    assert_empty waits
    assert_equal 1, error.attempts
  end
end

class LrcLibFailureTest < LrcLibClientTestCase
  test "a busy source reads as unavailable rather than a defect in this app" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 503, json_headers, JSON.generate(name: "ServerOverloaded") ] }
    end

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection).search("the kiss", retries: false)
    end

    assert_predicate error, :source_unavailable?
  end

  test "a hung source reads as unavailable" do
    connection = connection_with do |stub|
      stub.get("/api/search") { raise Faraday::TimeoutError }
    end

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection).search("the kiss", retries: false)
    end

    assert_predicate error, :source_unavailable?
  end

  test "a payload this app cannot read is a defect" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 200, json_headers, JSON.generate("error" => "nope") ] }
    end

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection).search("the kiss", retries: false)
    end

    refute_predicate error, :source_unavailable?
  end

  test "stops retrying once the retry budget is spent" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 503, json_headers, "{}" ] }
    end
    waits = []
    times = [ 0.0, 0.1, LrcLibClient::RETRY_BUDGET_SECONDS ]
    clock = -> { times.shift || LrcLibClient::RETRY_BUDGET_SECONDS }

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(
        connection: connection,
        sleeper: ->(seconds) { waits << seconds },
        clock: clock,
        jitter: ->(seconds) { seconds }
      ).search("the kiss")
    end

    assert_equal [ LrcLibClient::DEFAULT_RETRY_WAIT ], waits
    assert_equal 2, error.attempts
  end

  test "retries a connection failure and answers on the next try" do
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        raise Faraday::ConnectionFailed, "connection reset" if calls == 1

        [ 200, json_headers, JSON.generate([ result(id: 1, title: "The Kiss") ]) ]
      end
    end
    waits = []

    results = LrcLibClient.new(
      connection: connection,
      sleeper: ->(seconds) { waits << seconds },
      jitter: ->(seconds) { seconds }
    ).search("the kiss")

    assert_equal [ 1 ], results.map(&:id)
    assert_equal 2, calls
    assert_equal [ LrcLibClient::DEFAULT_RETRY_WAIT ], waits
  end
end

class LrcLibBackoffTest < LrcLibClientTestCase
  test "backs off between retries so the source can recover" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 503, json_headers, "{}" ] }
    end
    waits = []

    assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(
        connection: connection,
        sleeper: ->(seconds) { waits << seconds },
        clock: -> { 0.0 },
        jitter: ->(seconds) { seconds }
      ).search("the kiss")
    end

    assert_equal [ LrcLibClient::DEFAULT_RETRY_WAIT, LrcLibClient::DEFAULT_RETRY_WAIT * 2 ], waits
  end

  test "spreads retry waits with jitter below the backoff" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 503, json_headers, "{}" ] }
    end
    waits = []

    assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(
        connection: connection,
        sleeper: ->(seconds) { waits << seconds },
        clock: -> { 0.0 },
        jitter: ->(seconds) { seconds / 2 }
      ).search("the kiss")
    end

    assert_equal [ LrcLibClient::DEFAULT_RETRY_WAIT / 2, LrcLibClient::DEFAULT_RETRY_WAIT ], waits
  end

  test "the default jitter stays below the backoff and above half of it" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 503, json_headers, "{}" ] }
    end
    waits = []

    assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(
        connection: connection,
        sleeper: ->(seconds) { waits << seconds },
        clock: -> { 0.0 }
      ).search("the kiss")
    end

    first, second = waits
    assert_operator first, :>=, LrcLibClient::DEFAULT_RETRY_WAIT / 2
    assert_operator first, :<, LrcLibClient::DEFAULT_RETRY_WAIT
    assert_operator second, :>=, LrcLibClient::DEFAULT_RETRY_WAIT
    assert_operator second, :<, LrcLibClient::DEFAULT_RETRY_WAIT * 2
  end

  test "a caller's timeout is the budget for retries as well" do
    calls = 0
    timeouts = []
    connection = connection_with do |stub|
      stub.get("/api/search") do |env|
        calls += 1
        timeouts << env.request.timeout
        [ 503, json_headers, "{}" ]
      end
    end
    waits = []
    times = [ 0.0, 0.6 ]
    clock = -> { times.shift || 0.6 }

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(
        connection: connection,
        sleeper: ->(seconds) { waits << seconds },
        clock: clock,
        jitter: ->(seconds) { seconds }
      ).search("the kiss", timeout: 1.0)
    end

    assert_equal 1, calls
    assert_equal [ 1.0 ], timeouts
    assert_empty waits
    assert_equal 1, error.attempts
  end

  test "a server error the client does not retry still reads as unavailable" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 507, json_headers, "{}" ] }
    end

    error = assert_raises(LrcLibClient::ServiceError) do
      LrcLibClient.new(connection: connection).search("the kiss", retries: false)
    end

    assert_predicate error, :source_unavailable?
  end
end

class LrcLibSearchTest < LrcLibClientTestCase
  test "search by fields asks the title and artist separately" do
    rows = [ result(id: 7, title: "Battle Belongs", artist: "Phil Wickham") ]
    connection = connection_with do |stub|
      stub.get("/api/search") do |env|
        assert_equal "Battle Belongs", env.params["track_name"]
        assert_equal "Phil Wickham", env.params["artist_name"]
        [ 200, json_headers, JSON.generate(rows) ]
      end
    end

    results = LrcLibClient.new(connection: connection)
      .search_by_fields(track_name: "Battle Belongs", artist_name: "Phil Wickham")

    assert_equal [ 7 ], results.map(&:id)
  end

  test "search cleans a video title that repeats the artist" do
    rows = [
      result(id: 1, title: "Phil Wickham - Battle Belongs (Official Lyric Video)", artist: "Phil Wickham"),
      result(id: 2, title: "Queen of the Night", artist: "Queen"),
      result(id: 3, title: "Song (Live at Wembley)", artist: "Somebody"),
      result(id: 4, title: "AC/DC - Thunderstruck", artist: "AC/DC")
    ]
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 200, json_headers, JSON.generate(rows) ] }
    end

    results = LrcLibClient.new(connection: connection).search("battle belongs")

    assert_equal [ "Battle Belongs", "Queen of the Night", "Song (Live at Wembley)", "Thunderstruck" ],
      results.map(&:title)
  end

  test "a caller's timeout bounds the request" do
    connection = connection_with do |stub|
      stub.get("/api/search") do |env|
        assert_equal 2.5, env.request.timeout
        [ 200, json_headers, "[]" ]
      end
    end

    assert_empty LrcLibClient.new(connection: connection).search("the kiss", retries: false, timeout: 2.5)
  end

  test "a search row carries the metadata a selection needs and no lyrics" do
    connection = connection_with do |stub|
      stub.get("/api/search") { [ 200, json_headers, JSON.generate([ result(id: 1, title: "The Kiss") ]) ] }
    end
    client = LrcLibClient.new(connection: connection, cache: ActiveSupport::Cache::MemoryStore.new)

    found = client.search("the kiss").first

    assert_equal 1, found.id
    assert_equal "The Kiss", found.title
    assert_equal "Judee Sill", found.artist
    assert_equal "Heart Food", found.album
    assert_equal 214.0, found.duration
    assert_empty found.lyrics
  end
end

class LrcLibCacheTest < LrcLibClientTestCase
  test "a repeated search is answered from the cache without asking the source" do
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        [ 200, json_headers, JSON.generate([ result(id: 1, title: "The Kiss") ]) ]
      end
    end
    client = LrcLibClient.new(connection: connection, cache: ActiveSupport::Cache::MemoryStore.new)

    first = client.search("the kiss")
    second = client.search("the kiss")

    assert_equal 1, calls
    assert_equal first.map(&:id), second.map(&:id)
    assert_equal "The Kiss", second.first.title
  end

  test "a repeated selection is answered from the cache with its lyrics" do
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/get/42") do
        calls += 1
        [ 200, json_headers, JSON.generate(result(id: 42, title: "The Kiss")) ]
      end
    end
    client = LrcLibClient.new(connection: connection, cache: ActiveSupport::Cache::MemoryStore.new)

    client.find(42)
    cached = client.find(42)

    assert_equal 1, calls
    assert_equal "Love, rising from the mists", cached.lyrics
  end

  test "an empty answer is cached so a miss does not ask again" do
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        [ 200, json_headers, "[]" ]
      end
    end
    client = LrcLibClient.new(connection: connection, cache: ActiveSupport::Cache::MemoryStore.new)

    assert_empty client.search("a song nobody wrote")
    assert_empty client.search("a song nobody wrote")

    assert_equal 1, calls
  end

  test "a failed request is not cached" do
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        [ 503, json_headers, "{}" ]
      end
    end
    client = LrcLibClient.new(connection: connection, cache: ActiveSupport::Cache::MemoryStore.new)

    2.times do
      assert_raises(LrcLibClient::ServiceError) { client.search("the kiss", retries: false) }
    end

    assert_equal 2, calls
  end
end

class LrcLibStaleCacheTest < LrcLibClientTestCase
  test "serves the last answered search when the source is down after the cache expires" do
    cache = ActiveSupport::Cache::MemoryStore.new
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        if calls == 1
          [ 200, json_headers, JSON.generate([ result(id: 1, title: "The Kiss") ]) ]
        else
          [ 503, json_headers, "{}" ]
        end
      end
    end
    client = LrcLibClient.new(
      connection: connection,
      cache: cache,
      sleeper: ->(_seconds) { },
      jitter: ->(seconds) { seconds }
    )

    first = client.search("the kiss")
    travel(LrcLibClient::CACHE_TTL + 1.minute) do
      second = client.search("the kiss")

      assert_equal first.map(&:id), second.map(&:id)
      assert_equal "The Kiss", second.first.title
    end

    assert_operator calls, :>=, 2
  end

  test "serves the last answered selection when the source is down after the cache expires" do
    cache = ActiveSupport::Cache::MemoryStore.new
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/get/42") do
        calls += 1
        if calls == 1
          [ 200, json_headers, JSON.generate(result(id: 42, title: "The Kiss")) ]
        else
          [ 503, json_headers, "{}" ]
        end
      end
    end
    client = LrcLibClient.new(
      connection: connection,
      cache: cache,
      sleeper: ->(_seconds) { },
      jitter: ->(seconds) { seconds }
    )

    first = client.find(42)
    travel(LrcLibClient::CACHE_TTL + 1.minute) do
      cached = client.find(42)

      assert_equal first.id, cached.id
      assert_equal "Love, rising from the mists", cached.lyrics
    end

    assert_operator calls, :>=, 2
  end

  test "does not serve an empty answer as stale" do
    cache = ActiveSupport::Cache::MemoryStore.new
    calls = 0
    connection = connection_with do |stub|
      stub.get("/api/search") do
        calls += 1
        if calls == 1
          [ 200, json_headers, "[]" ]
        else
          [ 503, json_headers, "{}" ]
        end
      end
    end
    client = LrcLibClient.new(
      connection: connection,
      cache: cache,
      sleeper: ->(_seconds) { },
      jitter: ->(seconds) { seconds }
    )

    assert_empty client.search("a song nobody wrote")
    travel(LrcLibClient::EMPTY_CACHE_TTL + 1.minute) do
      assert_raises(LrcLibClient::ServiceError) { client.search("a song nobody wrote") }
    end
  end
end
