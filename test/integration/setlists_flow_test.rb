require "test_helper"

class SetlistTestCase < ActionDispatch::IntegrationTest
  STREAM = { "Accept" => "text/vnd.turbo-stream.html" }.freeze

  private

  def paste(*lines)
    post setlists_path, params: { setlist: { list: lines.join("\n") } }
    Setlist.last.tap { |setlist| assert_redirected_to setlist_path(setlist) }
  end

  def match_all(setlist)
    setlist.songs.pending.each do |song|
      post match_setlist_song_path(setlist, song), headers: STREAM
      assert_response :success
    end
  end

  def answer(song, **params)
    patch setlist_song_path(song.setlist, song), params: { setlist_song: params }, headers: STREAM
  end

  def catalog(count) = FakeSongCatalog.new(*(1..count).map { |n| [ "Tune#{n}", "Singer#{n}" ] })
end

class SetlistsFlowTest < SetlistTestCase
  test "a pasted list becomes a free book with an offer for the exact songs left over" do
    with_songbook_checkout do
      with_lrc_lib_client(catalog(12)) do
        assert_setlist_entry_offer

        setlist = paste(*(1..12).map { |n| "Tune#{n}" }, "Nowhere to be found")
        match_and_check_summary(setlist)

        book = create_free_book(setlist)
        assert_upgrade_offer(setlist, book)
      end
    end
  end

  test "without checkout the list fills a book of twenty-five and names no price" do
    with_lrc_lib_client(catalog(27)) do
      assert_unpriced_entry
      setlist = paste(*(1..27).map { |n| "Tune#{n}" })
      match_all(setlist)
      assert_no_match(/\$6/, response.body)
      post songbook_setlist_path(setlist)
      assert_equal 25, setlist.reload.songbook.entries.count
      follow_redirect!
      assert_select "form[action*=checkout]", count: 0
    end
  end

  test "a rejected list keeps the text" do
    post setlists_path, params: { setlist: { list: "Only <one>" } }
    assert_response :unprocessable_content
    assert_select "textarea[aria-invalid=true]", "Only <one>"
    assert_select "#error-list", /at least 2 songs/
  end

  test "switching the feature off hides the way in but keeps lists people already have" do
    setlist = paste("Tune1", "Tune2")
    with_setlists(false) do
      get root_path
      assert_select "a[href='#{new_setlist_path}']", count: 0
      get new_setlist_path
      assert_redirected_to root_path
      assert_no_difference("Setlist.count") { post setlists_path, params: { setlist: { list: "A\nB" } } }
      get setlist_path(setlist)
      assert_response :success
    end
  end

  test "an unknown list and an empty one explain themselves" do
    get setlist_path("nope")
    assert_redirected_to root_path
    setlist = paste("Tune1", "Tune2")
    post songbook_setlist_path(setlist)
    assert_redirected_to setlist_path(setlist)
    follow_redirect!
    assert_select "[role=alert]", /no songs to add yet/
  end

  private

  def with_setlists(value)
    previous = Rails.configuration.x.setlists_enabled
    Rails.configuration.x.setlists_enabled = value
    yield
  ensure
    Rails.configuration.x.setlists_enabled = previous
  end

  def assert_setlist_entry_offer
    get root_path
    assert_select "a[href='#{new_setlist_path}'][data-turbo-frame=_top]", "Paste your setlist"
    get new_setlist_path
    assert_select "form[data-analytics-submit='Setlist Submitted'] textarea[required]"
    assert_select ".entry-link-note", /first 10 songs are free.*\$6\.99/
  end

  def match_and_check_summary(setlist)
    get setlist_path(setlist)
    assert_select "meta[name=robots][content*=noindex]"
    assert_select "[data-setlist-target=pending]", 13
    match_all(setlist)
    assert_select "turbo-stream[target=setlist_summary]", /12 of 13 songs found/
    assert_select "turbo-stream", /You can add the other 2 for \$6\.99/
  end

  def assert_upgrade_offer(setlist, book)
    assert_select "#songbook-capacity" do
      assert_select "h2", "We found 12 of your 13 songs"
      assert_select "form[action='#{songbook_checkout_path(book)}'] button.button-primary", "Add 2 songs for $6.99"
    end
    assert_select "#songbook-capacity[data-analytics-props*=setlist]"
    assert_select ".setlist-return a[href='#{setlist_path(setlist)}']"
    assert_select ".setlist-return form", count: 0
  end

  def create_free_book(setlist)
    post songbook_setlist_path(setlist)
    book = setlist.reload.songbook
    assert_redirected_to songbook_path(book)
    follow_redirect!
    assert_select "body[data-created-songbook-origin=setlist]"
    book
  end

  def assert_unpriced_entry
    get new_setlist_path
    assert_no_match(/\$/, css_select(".entry-link-note").text)
  end
end

class SetlistSongsFlowTest < SetlistTestCase
  test "a line can be corrected, reworded, pasted and left out" do
    with_lrc_lib_client(shared_title_catalog) do
      setlist = paste("Hallelujah", "Our own song")
      match_all(setlist)
      shared, missing = setlist.songs.to_a
      assert_review_options(setlist, shared, missing)

      choose_version(shared)
      paste_missing_lyrics(missing)
      skip_and_reword(missing)

      skip_without_turbo(setlist, shared)
    end
  end

  test "a line is only reachable through its own list and only offered versions can be loaded" do
    client = catalog(3)
    with_lrc_lib_client(client) do
      setlist = paste("Tune1", "Tune2")
      assert_wrong_list_rejected(setlist)
      match_all(setlist)
      answer(setlist.songs.first, source_id: 3)
      assert_response :not_found
      assert_not_includes client.found, 3
    end
  end

  test "a busy server asks the browser to come back" do
    setlist = paste("Tune1", "Tune2")
    SetlistSongsController::LOOKUPS.acquire
    post match_setlist_song_path(setlist, setlist.songs.first), headers: STREAM
    assert_response :accepted
  ensure
    SetlistSongsController::LOOKUPS.release
  end

  test "an outage keeps the line, frees the lookup and explains a failed choice" do
    client = shared_title_catalog
    with_lrc_lib_client(client) do
      setlist = paste("Hallelujah", "Tune2")
      song = setlist.songs.first
      check_lookup_outage(client, setlist, song)
      match_all(setlist)
      check_choice_outage(client, song)
    end
  end

  test "a missing song is recorded as a search miss" do
    with_lrc_lib_client(catalog(1)) do
      setlist = paste("Tune1", "Nowhere")
      assert_difference("SearchMiss.count", 1) { match_all(setlist) }
      assert_equal "Nowhere", SearchMiss.last.query
    end
  end

  private

  def shared_title_catalog
    FakeSongCatalog.new([ "Hallelujah", "Jeff Buckley" ], [ "Hallelujah", "Leonard Cohen" ])
  end

  def assert_review_options(setlist, shared, missing)
    get setlist_path(setlist)
    assert_select "#setlist_song_#{shared.id}.is-check details[open] option", 2
    assert_select "#setlist_song_#{missing.id}.is-missing details[open]"
  end

  def choose_version(shared)
    answer(shared, source_id: 2)
    assert_select "turbo-stream[target='setlist_song_#{shared.id}']", /Leonard Cohen/
    assert shared.reload.matched?
  end

  def paste_missing_lyrics(missing)
    answer(missing, lyrics: "   ")
    assert missing.reload.missing?
    answer(missing, lyrics: "Sing it out")
    assert missing.reload.pasted?
  end

  def skip_and_reword(missing)
    answer(missing, skipped: true)
    assert_select "turbo-stream", /Put back/
    answer(missing, query: "Hallelujah Jeff Buckley")
    assert_select "turbo-stream [data-match-url], turbo-stream template", minimum: 1
    assert missing.reload.pending?
  end

  def skip_without_turbo(setlist, shared)
    patch setlist_song_path(setlist, shared), params: { setlist_song: { skipped: true } }
    assert_redirected_to setlist_path(setlist)
  end

  def assert_wrong_list_rejected(setlist)
    other = paste("Tune1", "Tune2")
    post match_setlist_song_path(other, setlist.songs.first), headers: STREAM
    assert_response :not_found
  end

  def check_lookup_outage(client, setlist, song)
    client.offline = true
    2.times do
      post match_setlist_song_path(setlist, song), headers: STREAM
      assert_response :service_unavailable
    end
    assert song.reload.pending?
    client.offline = false
  end

  def check_choice_outage(client, song)
    client.offline = true
    answer(song, source_id: 2)
    assert_response :service_unavailable
    assert_select "turbo-stream [role=alert], turbo-stream template", minimum: 1
    assert_equal "Jeff Buckley", song.reload.artist
  end
end
