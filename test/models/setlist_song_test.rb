require "test_helper"

class SetlistSongTest < ActiveSupport::TestCase
  test "a line that names title and artist is certain in either order" do
    client = FakeSongCatalog.new([ "Hallelujah", "Jeff Buckley" ], [ "Hallelujah", "Leonard Cohen" ])
    [ "Hallelujah - Leonard Cohen", "Leonard Cohen - Hallelujah", "hallelujah leonard cohen" ].each do |query|
      song = match(query, client)
      assert_equal [ "matched", "Leonard Cohen" ], [ song.status, song.artist ], query
      assert_equal "Hallelujah lyric line", song.lyrics
    end
  end

  test "a title several artists share asks to be checked and a unique one does not" do
    client = FakeSongCatalog.new([ "Hallelujah", "Jeff Buckley" ], [ "Hallelujah", "Leonard Cohen" ], [ "Jolene", "Dolly Parton" ])
    shared = match("Hallelujah", client)
    assert shared.check?
    assert_equal 2, shared.candidates.size
    assert match("Jolene", client).matched?
  end

  test "a second artist beyond the first five recordings still makes the title ambiguous" do
    recordings = Array.new(5) { [ "Hallelujah", "Jeff Buckley" ] }
    client = FakeSongCatalog.new(*recordings, [ "Hallelujah", "Leonard Cohen" ])

    song = match("Hallelujah", client)

    assert song.check?
    assert_equal [ "Jeff Buckley", "Leonard Cohen" ], song.candidates.pluck("artist")
  end

  test "the version on the most albums is suggested first, and a swapped record is not" do
    client = FakeSongCatalog.new([ "Jolene", "Cover Band" ], [ "Jolene", "Dolly Parton" ], [ "Jolene", "Dolly Parton" ],
      [ "Frank Sinatra", "My Way" ], [ "My Way", "Frank Sinatra" ], [ "My Way", "Frank Sinatra" ])
    assert_equal "Dolly Parton", match("Jolene", client).artist
    assert_equal "My Way", match("My Way - Frank Sinatra", client).title
  end

  test "a record without printable lyrics is passed over, and none at all is missing" do
    client = FakeSongCatalog.new([ "Jolene", "Karaoke", "" ], [ "Jolene", "Dolly Parton" ], [ "Silence", "Nobody", "" ])
    assert_equal "Dolly Parton", match("Jolene", client).artist
    assert match("Silence", client).missing?
    assert match("Unknown tune", client).missing?
  end

  test "an outage leaves the line pending" do
    client = FakeSongCatalog.new([ "Jolene", "Dolly Parton" ])
    client.offline = true
    song = line("Jolene")
    assert_raises(LrcLibClient::ServiceError) { song.find_match!(client:) }
    assert song.reload.pending?
    client.offline = false
    song.find_match!(client:)
    assert song.matched?
    assert_nil song.find_match!(client:), "a settled line is not looked up again"
  end

  test "only an offered version with lyrics can be chosen" do
    client = FakeSongCatalog.new([ "Hallelujah", "Jeff Buckley" ], [ "Hallelujah", "Leonard Cohen", "" ], [ "Other", "Someone" ])
    song = match("Hallelujah", client)
    assert_raises(ActiveRecord::RecordNotFound) { song.choose!(3, client:) }
    assert_raises(LrcLibClient::NotFoundError) { song.choose!(2, client:) }
    assert_equal "Jeff Buckley", song.reload.artist
  end

  test "pasted lyrics print under the visitor's words without a source" do
    song = line("Our school song")
    song.paste!("Sing together")
    book = Songbook.create!
    song.place!(book)
    assert_equal [ "Our school song", "Sing together", nil ],
      book.lyrics.sole.then { |lyric| [ lyric.title, lyric.lyrics, lyric.source_url ] }
    assert_nil song.reload.lyrics
    song.reword!("Something else")
    assert_equal "Our school song", song.reload.query, "a placed line belongs to the book"
  end

  test "rewording clears the old answer" do
    client = FakeSongCatalog.new([ "Jolene", "Dolly Parton" ])
    song = match("Jolene", client)
    song.reword!("  Creep   Radiohead ")
    assert_equal [ "Creep Radiohead", "pending", nil, nil ], [ song.query, song.status, song.lyrics, song.source_id ]
  end

  private

  def line(query) = Setlist.create!.songs.create!(query:, position: 1)

  def match(query, client)
    line(query).tap { |song| song.find_match!(client:) }
  end
end
