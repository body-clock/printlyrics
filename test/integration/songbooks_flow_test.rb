require "test_helper"

class SongbooksFlowTest < ActionDispatch::IntegrationTest
  test "the offer gathers the visit's sheets in the order they were made" do
    first = generate_sheet(title: "First Song")
    second = generate_sheet(title: "Second Song")

    get root_path

    assert_select "form[action='#{songbooks_path}']" do
      assert_select "input[name='lyric_tokens[]'][value='#{first.token}']"
      assert_select "input[name='lyric_tokens[]'][value='#{second.token}']"
    end

    post songbooks_path, params: { lyric_tokens: [ first.token, second.token ] }

    assert_equal [ "First Song", "Second Song" ], Songbook.last.lyrics.map(&:title)
  end

  test "an unrelated set does not consume the creation marker" do
    created = create_from_offer
    other = Songbook.start_with(Lyric.create!(lyrics: "Other line"))

    get songbook_path(other)
    assert_response :success
    assert_select "body[data-created-songbook-size]", count: 0

    get songbook_path(created)

    assert_response :success
    assert_select "body[data-created-songbook-size='2']", count: 1
    assert_select "body[data-created-songbook-origin='offer']", count: 1
  end

  test "the creation event reports the size the set had when it was created" do
    first = generate_sheet(title: "First Song")
    second = generate_sheet(title: "Second Song")

    post songbooks_path, params: { lyric_tokens: [ first.token, second.token ] }
    songbook = Songbook.last
    songbook.append!(Lyric.create!(lyrics: "Third line", title: "Third Song"))

    get songbook_path(songbook)

    assert_response :success
    assert_select "body[data-created-songbook-size='2']", count: 1
  end

  test "the second sheet a visit makes carries the offer with it" do
    generate_sheet(title: "First Song")
    post lyrics_path, params: { lyric: { title: "Second Song", lyrics: "Second line" } }
    follow_redirect!

    assert_response :success
    assert_select ".songbook-prompt", text: /2 sheets/
  end

  test "a sheet the visitor did not generate does not join the visit" do
    shared = Lyric.create!(lyrics: "Someone else's line", title: "Shared Sheet")

    get lyric_path(shared)

    assert_select "body[data-visit-sheet-count='0']"
    assert_select ".songbook-prompt", count: 0
  end

  test "opening a shared sheet during a pending offer starts a book with that sheet alone" do
    generate_sheet(title: "First Song")
    generate_sheet(title: "Second Song")
    shared = Lyric.create!(lyrics: "Another line")

    get lyric_path(shared)

    assert_select ".songbook-prompt", count: 0
    assert_select ".control-bar input[name='lyric_token'][value='#{shared.token}']"
    assert_select "input[name='lyric_tokens[]']", count: 0
  end

  test "dismissing the offer settles it for the rest of the visit" do
    generate_sheet(title: "First Song")
    generate_sheet(title: "Second Song")
    assert_select ".songbook-prompt .button-songbook"

    delete songbook_offer_path

    get root_path
    assert_select ".songbook-prompt", count: 0

    # A later sheet in the same visit does not ask again, and the answer is the
    # server's, so it holds for every page it renders.
    generate_sheet(title: "Third Song")
    assert_select ".songbook-prompt, #songbook-offer", count: 0
  end

  test "accepting the offer settles it for the rest of the visit" do
    first = generate_sheet(title: "First Song")
    second = generate_sheet(title: "Second Song")

    post songbooks_path, params: { lyric_tokens: [ first.token, second.token ] }
    assert_redirected_to songbook_path(Songbook.last)

    get root_path

    assert_response :success
    assert_select ".songbook-prompt, #songbook-offer", count: 0
  end

  private

  def create_from_offer
    first = generate_sheet(title: "First Song")
    second = generate_sheet(title: "Second Song")

    post songbooks_path, params: { lyric_tokens: [ first.token, second.token ] }
    Songbook.last
  end
end

class SongbookCreationFlowTest < ActionDispatch::IntegrationTest
  test "a song added to a set joins the visit like any other sheet" do
    generate_sheet(title: "First Song")
    songbook = Songbook.start_with(Lyric.last)

    post lyrics_path, params: {
      songbook: songbook.token,
      lyric: { title: "Second Song", lyrics: "Second line" }
    }
    follow_redirect!

    # The generation landed on the set rather than on the sheet's own page, and
    # the visit counts it the same way: the second sheet is what the count says.
    assert_response :success
    assert_select "body[data-visit-sheet-count='2']"
    assert_select ".songbook-track", count: 2
  end

  test "adding another song from a generated page goes on to the entry form" do
    lyric = Lyric.create!(lyrics: "First line", title: "First Song")

    post songbooks_path, params: { lyric_token: lyric.token, then: "add_song" }

    songbook = Songbook.last
    assert_equal [ lyric.id ], songbook.lyrics.pluck(:id)
    assert_redirected_to root_path(songbook: songbook.token)
    follow_redirect!
    assert_select ".songbook-context", /Adding to a songbook with 1 song/
  end

  test "an unknown destination value still lands on the set" do
    lyric = Lyric.create!(lyrics: "First line")

    post songbooks_path, params: { lyric_token: lyric.token, then: "https://example.com" }

    assert_redirected_to songbook_path(Songbook.last)
  end

  test "starting a songbook from an unknown page returns to the form" do
    assert_no_difference "Songbook.count" do
      post songbooks_path, params: { lyric_token: "missing-token" }
    end

    assert_redirected_to root_path
  end

  test "a set built from several sheets keeps the order they were sent in" do
    lyrics = 3.times.map { |index| Lyric.create!(lyrics: "Line #{index}", title: "Song #{index}") }

    post songbooks_path, params: { lyric_tokens: [ lyrics[2].token, lyrics[0].token, lyrics[1].token ] }

    songbook = Songbook.last
    assert_redirected_to songbook_path(songbook)
    assert_equal [ "Song 2", "Song 0", "Song 1" ], songbook.lyrics.map(&:title)
  end

  test "a set drops sheets that are unknown, expired, or repeated" do
    keep = Lyric.create!(lyrics: "Keep this", title: "Keep")
    expired = Lyric.create!(lyrics: "Gone", title: "Gone", expires_at: 1.minute.ago)

    post songbooks_path, params: {
      lyric_tokens: [ keep.token, "missing-token", expired.token, keep.token ]
    }

    assert_equal [ keep.id ], Songbook.last.lyrics.pluck(:id)
  end

  test "a set with no usable sheet returns to the form" do
    assert_no_difference "Songbook.count" do
      post songbooks_path, params: { lyric_tokens: [ "missing-token" ] }
    end

    assert_redirected_to root_path
  end

  test "a set is bounded to what one session can hold" do
    lyrics = (Songbook::MAX_SONGS + 2).times.map { |index| Lyric.create!(lyrics: "Line #{index}") }

    post songbooks_path, params: { lyric_tokens: lyrics.map(&:token) }

    assert_equal Songbook::MAX_SONGS, Songbook.last.lyrics.count
  end

  test "a full set leaves the next song on its own page" do
    lyrics = Songbook::MAX_SONGS.times.map { |index| Lyric.create!(lyrics: "Line #{index}") }
    songbook = Songbook.start_with(*lyrics)

    submit_overflow_song(songbook)

    generated = Lyric.last
    assert_redirected_to lyric_path(generated)
    assert_equal Songbook::MAX_SONGS, songbook.entries.count
    assert_not_includes songbook.lyrics, generated
    follow_redirect!
    assert_select "[role=alert]", /already holds 25 songs/
  end

  private

  def submit_overflow_song(songbook)
    post lyrics_path, params: {
      songbook: songbook.token,
      lyric: { title: "One More", lyrics: "A line that does not fit" }
    }
  end
end

class SongbookEntryFlowTest < ActionDispatch::IntegrationTest
  test "generating from the songbook context appends the song and lands on the set" do
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First line", title: "First Song"))

    add_second_song(songbook)

    assert_redirected_to songbook_path(songbook)
    follow_redirect!
    assert_response :success
    assert_equal [ "First Song", "Second Song" ],
      css_select("[data-preview-song] .lyric-header h1").map(&:text)

    # One mark for the response, not one per song: it is the site's, and the
    # preview clones it onto every page it builds.
    assert_select "template[data-preview-mark] svg[aria-hidden='true']", count: 1
    assert_select "template[data-preview-mark] .sheet-mark-label", "printlyrics.app"
  end

  test "a stale songbook token generates an ordinary single page" do
    post lyrics_path, params: {
      songbook: "missing-token",
      lyric: { title: "Solo", lyrics: "A line" }
    }

    assert_redirected_to lyric_path(Lyric.last)
    assert_equal 0, Songbook.count
  end

  test "the generated page event follows an appended song onto the set" do
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First line", title: "First Song"))

    post lyrics_path, params: {
      songbook: songbook.token,
      lyric: { title: "Second Song", lyrics: "Second line" }
    }
    follow_redirect!
    assert_select "body[data-generated-page-key='#{Lyric.last.token}']", count: 1

    get songbook_path(songbook)
    assert_select "body[data-generated-page-key]", count: 0
  end

  test "an unrelated set does not consume the generated page's marker" do
    post lyrics_path, params: { lyric: { title: "Generated Song", lyrics: "A printable line" } }
    generated = Lyric.last
    other = Songbook.start_with(Lyric.create!(lyrics: "Other line"))

    get songbook_path(other)
    assert_response :success
    assert_select "body[data-generated-page-key]", count: 0

    get lyric_path(generated)

    assert_response :success
    assert_select "body[data-generated-page-key='#{generated.token}']", count: 1
  end

  test "the entry form carries the songbook and ignores an unknown one" do
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First line"))

    get root_path(songbook: songbook.token)

    assert_response :success
    assert_select "input[name='songbook'][value='#{songbook.token}']", count: 2
    assert_select "meta[name='robots'][content='noindex, nofollow']", 1

    get root_path(songbook: "missing-token")

    assert_response :success
    assert_select "input[name='songbook']", count: 0
    assert_select "meta[name='robots'][content*='index, follow']", 1
  end

  test "the songbook survives search and selection" do
    client = selection_client
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First line"))

    with_lrc_lib_client(client) do
      post search_lyrics_path, params: { query: "judee sill", songbook: songbook.token }

      assert_response :success
      assert_select "form[action='#{select_lyrics_path}'] input[name='songbook'][value='#{songbook.token}']", count: 1

      post select_lyrics_path, params: { result_id: 42, query: "judee sill", songbook: songbook.token }

      assert_response :success
      assert_select "form[action='#{lyrics_path}'] input[name='songbook'][value='#{songbook.token}']", count: 1
    end
  end

  private

  def add_second_song(songbook)
    post lyrics_path, params: {
      songbook: songbook.token,
      lyric: { title: "Second Song", artist: "An Artist", lyrics: "Second line" }
    }
  end

  def source_song
    LrcLibResult.new(
      id: 42, title: "The Kiss", artist: "Judee Sill", album: "Heart Food", duration: 214.0,
      plain_lyrics: "[Verse]\nLove, rising from the mists",
      synced_lyrics: nil,
      instrumental: false
    )
  end

  def selection_client
    result = source_song
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [ result ] }
    client.define_singleton_method(:find) { |_| result }
    client
  end
end

class SongbookAccessFlowTest < ActionDispatch::IntegrationTest
  test "the set is not indexable and stays out of the sitemap" do
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First line"))

    get songbook_path(songbook)

    assert_response :success
    assert_select "meta[name='robots'][content='noindex, nofollow']", 1
    assert_select "link[rel='canonical'][href='#{songbook_url(songbook)}']", 1
    assert_select "meta[property='og:url'][content='#{songbook_url(songbook)}']", 1

    get sitemap_path

    assert_response :success
    assert_no_match songbook.token, response.body
  end

  test "removing a song drops it from the set" do
    first = Lyric.create!(lyrics: "First line", title: "First Song")
    second = Lyric.create!(lyrics: "Second line", title: "Second Song")
    songbook = Songbook.start_with(first)
    songbook.append!(second)

    delete songbook_song_path(songbook, second.token)

    assert_redirected_to songbook_path(songbook)
    follow_redirect!
    assert_equal [ "First Song" ], css_select("[data-preview-song] .lyric-header h1").map(&:text)
  end

  test "an empty songbook offers to add a song without printing a blank book" do
    lyric = Lyric.create!(lyrics: "First line")
    songbook = Songbook.start_with(lyric)
    delete songbook_song_path(songbook, lyric.token)
    follow_redirect!

    assert_select ".control-bar a[href=?]", root_path(songbook: songbook.token)
    assert_select ".songbook-binder", /empty/
    assert_select "[data-action='preview#print'], .segmented-control, .song-format-dock", count: 0
  end

  test "removing a song from another set leaves this one alone" do
    mine = Lyric.create!(lyrics: "Mine", title: "Mine")
    theirs = Lyric.create!(lyrics: "Theirs", title: "Theirs")
    songbook = Songbook.start_with(mine)
    other = Songbook.start_with(theirs)

    delete songbook_song_path(songbook, theirs.token)

    assert_equal [ mine.id ], songbook.reload.lyrics.pluck(:id)
    assert_equal [ theirs.id ], other.reload.lyrics.pluck(:id)
  end

  test "expired and unknown songbooks return to the form" do
    expired = Songbook.create!(expires_at: 1.minute.ago)

    get songbook_path(expired)
    assert_redirected_to root_path

    get songbook_path("missing-token")
    assert_redirected_to root_path
  end
end
