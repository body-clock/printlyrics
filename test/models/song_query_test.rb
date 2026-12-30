require "test_helper"

class SongQueryTestCase < ActiveSupport::TestCase
  private

  def row(id: 1, title:, artist: "Somebody", album: "Some Album")
    LrcLibResult.new(
      id:, title:, artist:, album:,
      duration: 214.0,
      plain_lyrics: "A printable line",
      synced_lyrics: nil,
      instrumental: false
    )
  end
end

class SongQueryTest < SongQueryTestCase
  EXPECTED_ATTEMPTS = [
    [ :fields, "battle belongs phil wickham" ],
    [ :keywords, "battle belongs by phil wickham" ],
    [ :keywords, "battle belongs phil wickham" ],
    [ :keywords, "belongs" ],
    [ :keywords, "battle belongs" ],
    [ :keywords, "belongs phil" ],
    [ :keywords, "phil wickham" ],
    [ :keywords, "belongs phil wickham" ],
    [ :keywords, "battle phil wickham" ],
    [ :keywords, "battle belongs wickham" ]
  ].freeze

  test "strips the wrapping a visitor adds around a title" do
    assert_equal "jamaica farewell", SongQuery.new("LYRICS JAMAICA FAREWELL").cleaned
    assert_equal "battle belongs", SongQuery.new("Battle Belongs (Official Lyric Video)").cleaned
    assert_equal "loadmaster", SongQuery.new("loadmaster song").cleaned
  end

  test "leaves a link with nothing to search for" do
    assert SongQuery.new("https://open.spotify.com/track/0J87ieRdbGPItHA6qc3KCr?si=abc").blank?
  end

  test "trims the edges only, so a title's own words survive in the middle" do
    assert_equal "boom boom video night", SongQuery.new("Boom Boom Video Night").cleaned
  end

  test "treats a separated title and artist as fields" do
    query = SongQuery.new("Battle Belongs by Phil Wickham")

    assert_equal [ "battle belongs", "phil wickham" ], query.field_parts
  end

  test "asks a confident title-by-artist split before the keyword ladder" do
    attempts = SongQuery.new("Battle Belongs by Phil Wickham").attempts

    assert_equal :fields, attempts.first.kind
    assert_equal({ track_name: "battle belongs", artist_name: "phil wickham" }, attempts.first.params)
  end

  test "title retries preserve the wording and avoid ambiguous splits" do
    assert_equal "My Wedding Song", SongQuery.new("My Wedding Song BY Other Artist").retry_title
    assert_nil SongQuery.new("Stand by Me").retry_title
    assert_nil SongQuery.new("Judee Sill - The Kiss").retry_title
    assert_nil SongQuery.new("The Kiss").retry_title
  end

  test "keeps a one-word side of a by phrase out of the leading field attempt" do
    attempts = SongQuery.new("Stand by Me").attempts

    assert_equal :keywords, attempts.first.kind
    assert_equal "stand by me", attempts.first.params[:q]
    assert_includes attempts, SongQuery::Attempt.new(kind: :fields, params: { track_name: "stand", artist_name: "me" })
  end

  test "asks both directions of an ambiguous dash split" do
    attempts = SongQuery.new("Judee Sill - The Kiss").attempts

    assert_includes attempts, SongQuery::Attempt.new(kind: :fields, params: { track_name: "judee sill", artist_name: "the kiss" })
    assert_includes attempts, SongQuery::Attempt.new(kind: :fields, params: { track_name: "the kiss", artist_name: "judee sill" })
    assert_equal :keywords, attempts.first.kind
  end

  test "asks in the visitor's own words before broadening" do
    attempts = SongQuery.new("Battle Belongs by Phil Wickham").attempts

    actual = attempts.map { |attempt| [ attempt.kind, attempt.params[:q] || attempt.params.values.join(" ") ] }
    assert_equal EXPECTED_ATTEMPTS, actual
  end

  test "keeps a title that merely contains the word by" do
    query = SongQuery.new("Stand by Me")

    # "by" is a field separator only when the visitor used it that way; the
    # ladder still opens with the phrase exactly as typed.
    assert_equal "stand by me", query.attempts.first.params[:q]
  end

  test "makes one attempt when the visitor typed one word" do
    assert_equal [ [ :keywords, "pasantosa" ] ],
      SongQuery.new("Pasantosa").attempts.map { |attempt| [ attempt.kind, attempt.params[:q] ] }
  end
end

class SongQueryMatchingTest < SongQueryTestCase
  test "accepts the record the visitor meant despite a typo" do
    query = SongQuery.new("rikki dont loose thtat number")

    assert query.accepts?([ row(title: "Rikki Don't Lose That Number", artist: "Steely Dan") ])
  end

  test "accepts the record the visitor meant when the source spells a word its own way" do
    # The source holds "Taio Cruz"; the visitor typed "Taio Cruise", which is
    # three edits from it and no prefix of it, so the typo budget cannot reach.
    assert SongQuery.new("Dynamite taio cruise")
      .accepts?([ row(title: "Dynamite", artist: "Taio Cruz") ])
  end

  test "forgives one differently spelled word and not two" do
    # Every word here only shares three letters with the record's, so one
    # forgiven word does not carry a record the visitor did not ask for.
    assert_not SongQuery.new("brittany sparce womanizer")
      .accepts?([ row(title: "Woman", artist: "Britney Spars") ])
  end

  test "accepts a record that drops words the source never stored" do
    assert SongQuery.new("HAPPY TRAILS TO YOU").accepts?([ row(title: "Happy Trails", artist: "Quicksilver Messenger Service") ])
  end

  test "rejects a record that only shares the query's common words" do
    assert_not SongQuery.new("three little witches").accepts?([ row(title: "Three Little Birds", artist: "Bob Marley") ])
    assert_not SongQuery.new("Free, Larnelle Harris").accepts?([ row(title: "Unbelievable Love", artist: "Larnelle") ])
  end

  test "rejects the unrelated records the source answers some queries with" do
    assert_not SongQuery.new("God Never Gave Up on Me")
      .accepts?([ row(title: "Mighty God, Father, Friend", artist: "Ghost Ship") ])
    assert_not SongQuery.new("Blink james downey")
      .accepts?([ row(title: "I Miss You (James Guthrie Mix)", artist: "Blink-182") ])
  end

  test "does not count the album among the words the visitor typed" do
    assert_not SongQuery.new("God Never Gave Up on Me")
      .accepts?([ row(title: "Mighty God", artist: "Ghost Ship", album: "God Never Gave Up on Me") ])
  end

  test "does not accept a shorter word in place of the visitor's longer one" do
    assert_not SongQuery.new("Blink james downey")
      .accepts?([ row(title: "I Miss You (James Guthrie Mix)", artist: "Blink-182", album: "Down CDS") ])
  end

  test "keeps a record that carries every word the visitor typed" do
    assert SongQuery.new("Battle Belongs by Phil Wickham")
      .accepts?([ row(title: "Battle Belongs", artist: "Phil Wickham") ])
  end

  test "does not accept a single common word or letter" do
    result = row(title: "The Kiss", artist: "Judee Sill")

    assert_not SongQuery.new("the").accepts?([ result ])
    assert_not SongQuery.new("a").accepts?([ result ])
    assert_not SongQuery.new("T").accepts?([ result ])
    assert_not SongQuery.new("a").accepts?([ row(title: "A") ])
  end

  test "a number range preserves the order of the title" do
    query = SongQuery.new("9-5")

    assert query.accepts?([ row(title: "9 to 5", artist: "Dolly Parton") ])
    assert_not query.accepts?([ row(title: "5 to 9", artist: "Dolly Parton") ])
  end

  test "a digit cannot be the missing word in a longer title" do
    query = SongQuery.new("No. 1 Party Antheam")

    assert query.accepts?([ row(title: "No. 1 Party Anthem") ])
    assert_not query.accepts?([ row(title: "No. 2 Party Anthem") ])
    assert_not SongQuery.new("Seven Years Lukas Graham").accepts?([ row(title: "8 Years", artist: "Lukas Graham") ])
    assert_not SongQuery.new("1999").accepts?([ row(title: "1998") ])
  end

  test "a spacing correction must still match the requested performer" do
    query = SongQuery.new("Babycomback Player")

    assert_not query.accepts?([ row(title: "Baby Come Back", artist: "Another Band") ])
    assert_not query.accepts?([ row(title: "Baby", artist: "Player") ])
  end

  test "a split title cannot rely on just the first word" do
    assert_not SongQuery.new("Videophone").accepts?([ row(title: "Video Games") ])
  end
end

class SongQueryTitleTest < SongQueryTestCase
  test "a missing space preserves every word of the title including common words" do
    query = SongQuery.new("When Igo to Sleep")

    assert query.accepts?([ row(title: "When I Go to Sleep") ])
    assert SongQuery.new("LightoftheMoon").accepts?([ row(title: "Light of the Moon") ])
    assert_not query.accepts?([ row(title: "When I Go to Sleep Again") ])
    assert_not query.accepts?([ row(title: "When I Go", artist: "To Sleep") ])
    assert_not query.accepts?([ row(title: "When I Go to Dream") ])
  end

  test "one short typo is supported by two exact significant title words" do
    result = row(title: "Red Sky Calling")

    assert SongQuery.new("Red Sly Calling").accepts?([ result ])
    assert SongQuery.new("Red Sky Cal").accepts?([ row(title: "Red Sky Call") ])
    assert SongQuery.new("Red Syk Calling").accepts?([ result ])
    assert_not SongQuery.new("Red Sly").accepts?([ result ])
    assert_not SongQuery.new("Red Red Sly").accepts?([ row(title: "Red Red Sky") ])
    assert_not SongQuery.new("Red Sly Callign").accepts?([ result ])
    assert_not SongQuery.new("Red Sly Calling").accepts?([ row(title: "Red Sky", artist: "Calling") ])
    assert_not SongQuery.new("Red Sly Calling").accepts?([ row(title: "Calling Sky Red") ])
  end

  test "short spelling changes cannot substitute numbers or function words" do
    assert_not SongQuery.new("Red Ten Lights").accepts?([ row(title: "Red Tin Lights") ])
    assert_not SongQuery.new("Red 101 Lights").accepts?([ row(title: "Red 102 Lights") ])
    assert_not SongQuery.new("12").accepts?([ row(title: "1 2") ])
    assert_not SongQuery.new("Our Blue Moon").accepts?([ row(title: "Your Blue Moon") ])
    assert_not SongQuery.new("If Blue Moon").accepts?([ row(title: "Of Blue Moon") ])
    assert_not SongQuery.new("Rio Blue Moon").accepts?([ row(title: "Río Blue Moon") ])
  end

  test "the exact title outranks a short spelling variant" do
    exact = row(title: "Red Sky Calling")
    other = row(title: "Red Sly Calling")

    assert_equal [ exact, other ], SongQuery.new("Red Sky Calling").rank([ other, exact ], accepted_only: true)
  end
end

class SongQueryCommonTitleTest < SongQueryTestCase
  test "a title word stays when trimming it would leave nothing to identify the song" do
    { "YOUR SONG" => "your song", "Your Song lyrics" => "your song", "Song for You" => "song for you",
      "Song 2" => "song 2", "lyrics" => "", "7 lyrics" => "7" }.each do |typed, cleaned|
      assert_equal cleaned, SongQuery.new(typed).cleaned
    end
  end

  test "a title made of common words needs its whole ordered title" do
    query = SongQuery.new("Your Song")

    assert query.accepts?([ row(title: "Your Song", artist: "Elton John") ])
    assert SongQuery.new("Song for You").accepts?([ row(title: "A Song for You") ])
    assert_not query.accepts?([ row(title: "Love Song") ])
    assert_not query.accepts?([ row(title: "This Is Your Song") ])
  end

  test "a bracketed running time is ignored and a time in a title is not" do
    assert_equal "imagine john lennon", SongQuery.new("Imagine – John Lennon (3:03)").cleaned
    assert_equal "11 11", SongQuery.new("11:11").cleaned
  end
end

class SongQuerySpacingTest < SongQueryTestCase
  test "a split title word counts beside the performer" do
    query = SongQuery.new("home sick dayseeker")

    assert_includes query.attempts.map { |attempt| attempt.params[:q] }, "homesick dayseeker"
    assert query.accepts?([ row(title: "Homesick", artist: "Dayseeker") ])
    assert_not query.accepts?([ row(title: "Homesick", artist: "Another Band") ])
    assert_not query.accepts?([ row(title: "Homesickness", artist: "Dayseeker") ])
  end

  test "a capital inside a word marks a missing space without splitting names" do
    assert_equal "how loved you are", SongQuery.new("How LovedYou Are").attempts.second.params[:q]
    assert SongQuery.new("How LovedYou Are").accepts?([ row(title: "How Loved You Are") ])
    assert_nil SongQuery.new("Paul McCartney").spaced_words
  end
end

class SongQueryAccentTest < SongQueryTestCase
  test "matches Latin accents in either direction across title and artist" do
    assert SongQuery.new("Rio Leon").accepts?([ row(title: "Río", artist: "León") ])
    assert SongQuery.new("Lía by Nóva").accepts?([ row(title: "Lia", artist: "Nova") ])
    assert SongQuery.new("Lùa Sòl").accepts?([ row(title: "Sól", artist: "Lúa") ])
  end

  test "an exact short title ranks above its accent variant" do
    exact = row(id: 1, title: "Río", artist: "Luna")
    variant = row(id: 2, title: "Rio", artist: "Luna")

    assert_equal [ exact, variant ], SongQuery.new("Río Luna").rank([ variant, exact ], accepted_only: true)
  end

  test "requires distinct evidence from the title and artist" do
    query = SongQuery.new("Rio Sol")

    assert_not query.accepts?([ row(title: "Río Sol", artist: "Someone") ])
    assert_not query.accepts?([ row(title: "Elsewhere", artist: "Río Sol") ])
    assert_not query.accepts?([ row(title: "Río", artist: "Someone", album: "Sol") ])
    assert_not query.accepts?([ row(title: "Río Sol", artist: "Sol") ])
  end

  test "one short word cannot supply both sides of an accent match" do
    result = row(title: "Río", artist: "Río")

    assert_not SongQuery.new("Rio").accepts?([ result ])
    assert_not SongQuery.new("Rio by Rio").accepts?([ result ])
    assert_not SongQuery.new("Rio by the").accepts?([ result ])
  end

  test "an accent match must account for every significant word without another typo" do
    result = row(title: "Río", artist: "Solar")

    assert_not SongQuery.new("Rio Soler").accepts?([ result ])
    assert_not SongQuery.new("Rio Solar Moon").accepts?([ result ])
    assert_not SongQuery.new("Rio Solar 2").accepts?([ result ])
  end

  test "does not strip diacritics from other scripts" do
    assert_not SongQuery.new("φως Solar").accepts?([ row(title: "φώς", artist: "Solar") ])
  end
end

class SongQueryFallbackTest < SongQueryTestCase
  test "asks a compound title the visitor split into two words" do
    query = SongQuery.new("Margarita Ville")

    assert_includes query.attempts.map { |attempt| attempt.params[:q] }, "margaritaville"
    assert query.accepts?([ row(title: "Margaritaville", artist: "Jimmy Buffett") ])
  end

  test "does not accept a compound that only matches the artist" do
    assert_not SongQuery.new("Back Street")
      .accepts?([ row(title: "I Want It That Way", artist: "Backstreet Boys") ])
  end

  test "asks an adjacent pair beyond the first two words" do
    attempts = SongQuery.new("seven lucas graham").attempts.map { |attempt| attempt.params[:q] }

    assert_includes attempts, "lucas graham"
    assert SongQuery.new("a living prayer allison kraus")
      .accepts?([ row(title: "A Living Prayer", artist: "Alison Krauss") ])
  end

  test "asks the query without the word the source cannot match" do
    attempts = SongQuery.new("ashley mcbride kitchen light on").attempts.map { |attempt| attempt.params[:q] }

    assert_includes attempts, "ashley kitchen light"
  end

  test "drops a trailing qualifier before the leading words" do
    attempts = SongQuery.new("Battle Belongs Phil Wickham Acoustic").attempts.map { |attempt| attempt.params[:q] }

    assert_includes attempts, "battle belongs phil wickham"
  end

  test "asks each word alone, longest first" do
    attempts = SongQuery.new("Joanne Osborne").attempts.map { |attempt| attempt.params[:q] }

    assert_includes attempts, "osborne"
    assert_includes attempts, "joanne"
    assert_operator attempts.index("osborne"), :<, attempts.index("joanne")
  end

  test "bounds the ladder so a long query cannot ask without limit" do
    query = SongQuery.new("battle belongs today by phil wickham")

    assert_equal SongQuery::ATTEMPT_LIMIT, query.attempts.size
  end
end

class SongQueryRankingTest < SongQueryTestCase
  test "ranks the closest record first" do
    exact = row(id: 1, title: "Battle Belongs", artist: "Phil Wickham")
    partial = row(id: 2, title: "Belongs", artist: "Nobody")

    assert_equal [ exact, partial ], SongQuery.new("battle belongs phil wickham").rank([ partial, exact ])
  end

  test "ranks the plain title above a title with an appended qualifier" do
    qualified = row(id: 1, title: "Battle Belongs - Live", artist: "Phil Wickham")
    plain = row(id: 2, title: "Battle Belongs", artist: "Phil Wickham")

    assert_equal [ plain, qualified ], SongQuery.new("Battle Belongs Phil Wickham").rank([ qualified, plain ])
  end

  test "ranks the artist the visitor named above an unrelated performer" do
    other = row(id: 1, title: "Battle Belongs", artist: "Maranatha! Music")
    wanted = row(id: 2, title: "Battle Belongs", artist: "Phil Wickham")

    assert_equal [ wanted, other ], SongQuery.new("Battle Belongs Phil Wickham").rank([ other, wanted ])
  end
end
