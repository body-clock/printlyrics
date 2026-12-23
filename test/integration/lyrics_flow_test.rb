require "test_helper"

class LyricsFlowTestCase < ActionDispatch::IntegrationTest
  private

  # Honeybadger is disabled in the test environment, so the choice between an
  # Insights event and a fault is only observable if both calls are captured.
  def with_honeybadger_stubbed
    events = []
    faults = []
    originals = { event: Honeybadger.method(:event), notify: Honeybadger.method(:notify) }
    Honeybadger.define_singleton_method(:event) { |name, payload = {}| events << [ name, payload ] }
    Honeybadger.define_singleton_method(:notify) { |error, context: {}| faults << [ error, context ] }

    yield events, faults
  ensure
    originals.each { |name, method| Honeybadger.define_singleton_method(name, method) }
  end

  def app_version
    Rails.root.join("version.txt").read.strip
  end

  def catalog_result(title: "The Kiss", lyrics: "Love, rising")
    LrcLibResult.new(
      id: 42, title:, artist: "Judee Sill", album: "Heart Food", duration: 214,
      plain_lyrics: lyrics, synced_lyrics: nil, instrumental: false
    )
  end

  def selection_client
    result = catalog_result(lyrics: "[Verse]\nLove, rising from the mists")
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [ result ] }
    client.define_singleton_method(:find) { |_| result }
    client
  end
end

class LyricsFlowTest < LyricsFlowTestCase
  test "landing page presents search and manual entry with SEO metadata" do
    get root_path

    assert_response :success
    assert_site_metadata
    assert_social_metadata
    assert_app_icons
    assert_select "form[action='#{lyrics_path}']", count: 1
    assert_search_frame
    assert_query_input
    assert_application_schema
    assert_landing_content
  end

  test "collection URL redirects to the landing page" do
    get lyrics_path

    assert_redirected_to root_path
  end

  test "web app manifest uses translation-backed metadata" do
    get pwa_manifest_path(format: :json)

    assert_response :success
    manifest = JSON.parse(response.body)
    assert_equal I18n.t("application.name"), manifest.fetch("name")
    assert_equal I18n.t("pwa.manifest.description"), manifest.fetch("description")
  end

  private

  def assert_site_metadata
    assert_select "h1", "Find, format, and print song lyrics"
    assert_select "title", "Printable Song Lyrics - Find, Edit & Print | PrintLyrics"
    assert_select "meta[name='application-name'][content='PrintLyrics']", 1
    assert_select "meta[name='description'][content*='Find lyrics by song or artist']"
    assert_select "meta[name='robots'][content*='index, follow']", 1
  end

  def assert_social_metadata
    assert_select "meta[property='og:site_name'][content='PrintLyrics']", 1
    assert_select "meta[property='og:image'][content='#{root_url}social-card.png']", 1
    assert_select "meta[name='twitter:card'][content='summary_large_image']", 1
  end

  def assert_app_icons
    assert_select "link[rel='icon'][href='/favicon.svg'][sizes='any']", 1
    assert_select "link[rel='icon'][href='/favicon.ico'][sizes='48x48']", 1
    assert_select "link[rel='apple-touch-icon'][href='/apple-touch-icon.png']", 1
    assert_select "html[lang='#{I18n.locale}']", 1
    assert_select "link[rel='manifest'][href='#{pwa_manifest_path(format: :json)}'][type='application/manifest+json']", 1
  end

  def assert_search_labels
    assert_select "button[type='submit']" do
      assert_select "[data-lyric-search-target='idleLabel']", text: "Search"
      assert_select "[data-lyric-search-target='busyLabel']", text: /Searching/
    end
  end

  def assert_search_frame
    assert_select "turbo-frame#lyric_entry" do
      assert_select "[data-controller='lyric-search']" do
        assert_select "form[action='#{search_lyrics_path}'][data-turbo-frame='lyric_entry'][aria-busy='false']", count: 1
        assert_search_labels
      end
    end
  end

  def assert_query_input
    assert_select "input[name='query'][placeholder*='Song title']"
    assert_select "input[name='query'][aria-controls]", count: 0
    assert_select "input[name='query'][aria-expanded]", count: 0
  end

  def assert_application_schema
    assert_select "link[rel='canonical'][href='#{root_url}']"
    assert_select "script[type='application/ld+json']", /WebSite/
    assert_select "script[type='application/ld+json']", /WebApplication/
    assert_select "script[type='application/ld+json']", /UtilitiesApplication/
    assert_select "script[type='application/ld+json']", /\"price\":\"0\"/
  end

  def assert_landing_content
    assert_select ".intro p", /paste your own lyrics/i
    assert_select ".site-footer .app-version[aria-label='PrintLyrics version #{app_version}']", "v#{app_version}"
    assert_select "main", /No account/
    assert_select "script[data-website-id][data-auto-track='false']", count: 1
    assert_select "form[action='#{search_lyrics_path}'][data-action*='lyric-search#start']", count: 1
    assert_no_match(/Genius|AZLyrics|Song URL/, response.body)
  end
end

class ManualLyricCreationTest < LyricsFlowTestCase
  test "manual submission persists lyrics without trusting a source URL" do
    assert_difference("Lyric.count", 1) do
      post lyrics_path, params: { lyric: {
        title: "Another Day", artist: "Roy Harper",
        lyrics: "The kettle's on\n\nThe sun has gone", source_url: "https://lrclib.net/api/get/123"
      } }
    end

    lyric = Lyric.last
    assert_redirected_to lyric_path(lyric)
    assert_nil lyric.source_url
    assert_nil lyric.song
  end

  test "manual submission accepts missing metadata" do
    post lyrics_path, params: { lyric: { title: "", artist: "", lyrics: "A lyric without a title" } }

    assert_redirected_to lyric_path(Lyric.last)
  end

  test "blank manual submission renders the form with an error" do
    assert_no_difference([ "Lyric.count", "Song.count" ]) do
      post lyrics_path, params: { lyric: {
        title: "Untitled", artist: "",
        lyrics: " ", source_url: "https://lrclib.net/api/get/123"
      } }
    end

    assert_response :unprocessable_content
    assert_select "[role='alert'] #error-lyrics", /Please paste your lyrics/
    assert_select "#lyric_lyrics[aria-invalid='true'][aria-describedby='error-lyrics']"
    assert_select "input[name='lyric[source_url]']", count: 0
  end
end

class LyricEntryTest < LyricsFlowTestCase
  test "search returns selectable results without persisting lyrics" do
    assert_no_difference([ "Lyric.count", "Song.count" ]) do
      with_lrc_lib_client(selection_client) do
        post search_lyrics_path, params: { query: "judee sill the kiss" }
      end
    end

    assert_response :success
    assert_result_panel
    assert_selection_form
  end

  test "the entry panel offers the songbook once the visit holds two sheets" do
    get root_path
    assert_select ".songbook-prompt", count: 0

    # One sheet is not a set, so there is nothing to offer yet.
    generate_sheet(title: "First Song")
    get root_path
    assert_select ".songbook-prompt", count: 0

    generate_sheet(title: "Second Song")
    get root_path
    assert_select ".songbook-prompt", count: 0
    assert_select "#songbook-offer button", /Combine 2 sheets/
  end

  test "the entry panel offers nothing while a set is already being built" do
    generate_sheet(title: "First Song")
    generate_sheet(title: "Second Song")
    songbook = Songbook.start_with(Lyric.last)

    get root_path(songbook: songbook.token)

    assert_select ".songbook-prompt, #songbook-offer", count: 0
  end

  test "selecting a result fills the editable form without persisting" do
    assert_no_difference("Lyric.count") do
      with_lrc_lib_client(selection_client) do
        post select_lyrics_path, params: { result_id: "42", query: "judee sill the kiss" }
      end
    end

    assert_response :success
    assert_loaded_lyrics
  end

  private

  def assert_result_panel
    assert_select "section#song-search-results.search-results-panel[aria-label='Song search results']" do
      assert_select "[role='status']", /1 match/
      assert_select "button[type='button'][aria-label='Close search results']", count: 1
      assert_select "[role='list']", count: 1
    end
    assert_select "input[name='query'][aria-controls='song-search-results']"
  end

  def assert_result_button
    assert_select "button[data-lyric-search-target='resultButton']", /The Kiss/
    assert_select "button", /Judee Sill/
    assert_select "button", /Heart Food/
    assert_select "[data-lyric-search-target='resultBusy'][hidden]", /Loading lyrics/
  end

  def assert_selection_form
    assert_select "form[action='#{select_lyrics_path}'][aria-busy='false']" do
      assert_select "input[name='result_id'][value='42']"
      assert_select "input[id]", count: 0
      assert_select "[data-action*='lyric-search#selecting']"
      assert_select "[data-analytics-submit='Song Result Selected']"
      assert_result_button
    end
  end

  def assert_loaded_lyrics
    assert_select "[role='status']", /Lyrics loaded/
    assert_select "input[name='lyric[title]'][value='The Kiss']"
    assert_select "input[name='lyric[artist]'][value='Judee Sill']"
    assert_select "textarea[name='lyric[lyrics]']", /Love, rising/
    assert_select "input[type='hidden'][name='lyric[source_url]']", count: 0
    assert_select "input[type='hidden'][name='catalog_token']", count: 1
  end
end

class SourcedLyricCreationTest < LyricsFlowTestCase
  test "generating selected lyrics promotes the verified song" do
    result = catalog_result

    assert_difference([ "Lyric.count", "Song.count" ], 1) do
      submit_edited_lyrics(result)
    end

    lyric = Lyric.last
    assert_redirected_to lyric_path(lyric)
    assert_equal 42, lyric.song.source_id
    assert_equal "The Kiss", lyric.song.title
    assert_equal "My display title", lyric.title
    assert_equal "https://lrclib.net/api/get/42", lyric.source_url
  end

  test "invalid verified metadata returns the editable form without persistence" do
    result = catalog_result(title: "T" * 201)

    assert_no_difference([ "Lyric.count", "Song.count" ]) do
      submit_invalid_metadata(result)
    end

    assert_response :unprocessable_content
    assert_select "textarea[name='lyric[lyrics]']", /Love, rising/
    assert_select "input[name='lyric[source_url]']", count: 0
    # Retrying the same verified metadata can only fail again, so the form
    # drops the token and offers manual entry instead.
    assert_select "input[type='hidden'][name='catalog_token']", count: 0
    assert_select "[role='alert']", /couldn't be saved/
  end

  test "sourced submission does not round trip a source URL through the form" do
    result = catalog_result
    forged = "https://attacker.example/forged"

    post lyrics_path, params: {
      catalog_token: SongCatalogToken.issue(result),
      lyric: { artist: "Judee Sill", lyrics: "Love, rising", source_url: forged }
    }

    assert_redirected_to lyric_path(Lyric.last)
    assert_equal "https://lrclib.net/api/get/42", Lyric.last.source_url
  end

  private

  def submit_edited_lyrics(result)
    post lyrics_path, params: {
      catalog_token: SongCatalogToken.issue(result),
      lyric: {
        title: "My display title", artist: "My display artist", lyrics: "Love, rising",
        source_url: "https://attacker.example/forged"
      }
    }
  end

  def submit_invalid_metadata(result)
    post lyrics_path, params: {
      catalog_token: SongCatalogToken.issue(result),
      lyric: { title: "Display title", artist: "Display artist", lyrics: "Love, rising" }
    }
  end
end

class LyricLookupFailureTest < LyricsFlowTestCase
  test "selecting a removed song shows not-available message" do
    client = Object.new
    client.define_singleton_method(:find) { |_| raise LrcLibClient::NotFoundError }

    with_lrc_lib_client(client) do
      post select_lyrics_path, params: { result_id: "404", query: "the kiss" }
    end

    assert_response :unprocessable_content
    assert_select "#song-search-results [role='alert']", /That song is no longer available/
  end

  test "a failed lyrics lookup does not report the search itself as down" do
    client = unavailable_lookup

    with_lrc_lib_client(client) do
      post select_lyrics_path, params: { result_id: "42", query: "Lumiere" }
    end

    assert_response :service_unavailable
    assert_select "#song-search-results [role='alert']", /Those lyrics didn't load just now/
    assert_no_match(/Song search is temporarily unavailable/, response.body)
    assert_select "form[action='#{select_lyrics_path}'] input[name='result_id'][value='42']"
    assert_select "form[action='#{select_lyrics_path}'] input[name='query'][value='Lumiere']"
    assert_select "input[name='lyric[title]'][value='Lumiere']"
  end

  test "empty search and unavailable results render useful errors" do
    post search_lyrics_path, params: { query: " " }

    assert_response :unprocessable_content
    assert_select "#song-search-results [role='alert']", /Enter a song title or artist/

    client = Object.new
    client.define_singleton_method(:search) { |_, **| raise LrcLibClient::ServiceError }

    with_lrc_lib_client(client) do
      post search_lyrics_path, params: { query: "the kiss" }
    end

    assert_response :service_unavailable
    assert_select "#song-search-results [role='alert']", /Song search is temporarily unavailable/
  end

  test "a transient source overload is retried and the search still answers" do
    @calls = 0
    rows = spica_rows
    client = recovering_client

    with_lrc_lib_client(client) do
      post search_lyrics_path, params: { query: "spica" }
    end

    assert_response :success
    assert_select "#song-search-results [role='status']", /1 match/
    assert_equal 2, @calls
  end

  private

  def unavailable_lookup
    client = Object.new
    client.define_singleton_method(:find) do |_|
      raise LrcLibClient::ServiceError.new("LRCLIB answered 503 for /api/get/42")
    end
    client
  end

  def spica_rows
    [ {
      id: 7, trackName: "Spica", artistName: "Somebody", albumName: "Some Album",
      duration: 214.0, plainLyrics: "A printable line", syncedLyrics: nil, instrumental: false
    } ]
  end

  def search_response
    if @calls == 1
      [ 503, { "Content-Type" => "application/json" },
        JSON.generate(name: "ServerOverloaded", message: "The server is busy, please retry in a moment") ]
    else
      [ 200, { "Content-Type" => "application/json" }, JSON.generate(spica_rows) ]
    end
  end

  def search_stubs
    stubs = Faraday::Adapter::Test::Stubs.new
    stubs.get("/api/search") do
      @calls += 1
      search_response
    end
    stubs
  end

  def recovering_client
    stubs = search_stubs
    connection = Faraday.new(url: "https://lrclib.net") { |faraday| faraday.adapter(:test, stubs) }
    LrcLibClient.new(
      connection: connection,
      cache: ActiveSupport::Cache::MemoryStore.new,
      sleeper: ->(_seconds) { },
      jitter: ->(seconds) { seconds }
    )
  end
end

class LyricSourceReportingTest < LyricsFlowTestCase
  test "an expected source outage reaches Insights instead of opening a fault" do
    events, faults = reported_search(overloaded_client)

    assert_response :service_unavailable
    assert_empty faults
    assert_equal "lrclib_source_failure", events.first.first
    assert_equal "/api/search", events.first.last[:endpoint]
    assert_equal 503, events.first.last[:status]
    assert_equal 1, events.first.last[:attempts]
    assert_not_includes events.first.last.values, "the kiss"
  end

  test "a source failure the client did not anticipate still opens a fault" do
    events, faults = reported_search(malformed_response_client)

    assert_response :service_unavailable
    assert_empty events
    assert_equal 1, faults.size
    assert_equal "/api/search", faults.first.last[:endpoint]
  end

  test "search with no matches reports the empty result set" do
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [] }

    with_lrc_lib_client(client) do
      post search_lyrics_path, params: { query: "a song nobody wrote" }
    end

    assert_response :success
    assert_select "#song-search-results [role='status']", /No matches found/
    assert_select "input[name='query'][aria-controls='song-search-results']"
    assert_select "form[action='#{select_lyrics_path}']", count: 0
  end

  private

  def reported_search(client)
    with_honeybadger_stubbed do |events, faults|
      with_lrc_lib_client(client) do
        post search_lyrics_path, params: { query: "the kiss" }
      end
      [ events, faults ]
    end
  end

  def overloaded_client
    client = Object.new
    client.define_singleton_method(:search) do |_, **|
      raise LrcLibClient::ServiceError.new(
        "LRCLIB answered 503 for /api/search after 1 attempt in 1.11s",
        endpoint: "/api/search", status: 503, attempts: 1
      )
    end
    client
  end

  def malformed_response_client
    client = Object.new
    client.define_singleton_method(:search) do |_, **|
      raise LrcLibClient::ServiceError.new(
        "LRCLIB search answered with Hash instead of a list",
        endpoint: "/api/search"
      )
    end
    client
  end
end

class SharedLyricPageTest < LyricsFlowTestCase
  test "shareable page renders stanzas controls and structured metadata" do
    lyric = shared_lyric

    get lyric_path(lyric)

    assert_response :success
    assert_sheet_controls
    assert_sheet_metadata(lyric)
    assert_select "button[data-action='preview#print']", count: 1

    assert_sheet_mark
  end

  test "newly generated page carries the generation key without prompting for a use case" do
    post lyrics_path, params: {
      lyric: { title: "Practice Song", artist: "Home Singer", lyrics: "A printable line" }
    }

    follow_redirect!

    assert_response :success
    assert_select "body[data-generated-page-key]", count: 1
    assert_select "[data-use-case]", count: 0
    assert_select "[data-controller='print-feedback']", count: 0
  end

  test "an unrelated page does not consume the generated sheet's marker" do
    post lyrics_path, params: { lyric: { title: "Generated Song", lyrics: "A printable line" } }
    generated = Lyric.last
    other = Lyric.create!(lyrics: "Someone else's line", title: "Other Song")

    get lyric_path(other)
    assert_response :success
    assert_select "body[data-generated-page-key]", count: 0

    get lyric_path(generated)

    assert_response :success
    assert_select "body[data-generated-page-key='#{generated.token}']", count: 1
    assert_select ".feedback-prompt", count: 1
  end

  test "visiting a shareable page renews its retention" do
    lyric = Lyric.create!(lyrics: "A line", expires_at: 1.day.from_now)

    get lyric_path(lyric)

    assert_in_delta 180.days.from_now, lyric.reload.expires_at, 1.second
  end

  test "expired lyric pages are unavailable" do
    lyric = Lyric.create!(lyrics: "A line", expires_at: 1.minute.ago)

    get lyric_path(lyric)

    assert_redirected_to root_path
  end

  test "unknown lyric tokens return to the form" do
    get lyric_path(token: "missing-token")

    assert_redirected_to root_path
    follow_redirect!
    assert_select "[role='alert'] .flash-message", I18n.t("lyrics.errors.expired")
  end

  test "sitemap does not publish saved shareable lyric pages" do
    lyric = Lyric.create!(lyrics: "A line")

    get sitemap_path(format: :xml)

    assert_response :success
    assert_equal "application/xml", response.media_type
    assert_not_includes response.body, lyric_url(lyric)
    assert_includes response.body, root_url
  end

  private

  def shared_lyric
    Lyric.create!(
      title: "Downtown Lights",
      artist: "The Blue Nile",
      lyrics: "[Verse]\nSometimes I walk away\n\n[Chorus]\nThe downtown lights"
    )
  end

  def assert_sheet_controls
    assert_select "h1", "Downtown Lights"
    assert_select ".stanza", count: 2
    assert_select "[data-preview-target='page']"
    assert_select "[data-preview-value='auto'][aria-pressed=true]", text: "Best fit"
    assert_select "input[name=columns][value=auto]"
  end

  def assert_sheet_metadata(lyric)
    assert_select "script[type='application/ld+json']", /MusicRecording/
    assert_select "link[rel='canonical'][href='#{lyric_url(lyric)}']"
    assert_select "meta[property='og:title'][content='Downtown Lights lyrics by The Blue Nile']"
    assert_select "meta[name='robots'][content='noindex, nofollow']", 1
    assert_select "body[data-generated-page-key]", count: 0
  end

  def assert_sheet_mark
    # The mark a printed sheet carries. The address itself is inside the code, so
    # the code's own size is what the markup can be read for: it has to be the
    # code for the site's tagged address, not a shorter one.
    mark = SheetMark.new(root_url(utm_source: SheetMark::SOURCE))
    assert_select "template[data-preview-mark] svg[aria-hidden='true']" \
                  "[viewBox='0 0 #{mark.extent} #{mark.extent}']", count: 1
    assert_select "template[data-preview-mark] .sheet-mark-label", "printlyrics.app"
  end
end
