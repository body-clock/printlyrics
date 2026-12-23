require "test_helper"

class LyricPageCreationTestCase < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    Lyric.delete_all
    Song.delete_all
  end

  teardown do
    Lyric.delete_all
    Song.delete_all
  end

  private

  def build_operation(lyrics: "A printable line")
    result = source_result(lyrics)
    attributes = { title: "Edited title", artist: "Edited artist", lyrics:, source_url: result.source_url }
    LyricPageCreation.new(attributes:, catalog_token: SongCatalogToken.issue(result))
  end

  def source_result(lyrics)
    LrcLibResult.new(
      id: 42, title: "The Kiss", artist: "Judee Sill", album: "Heart Food",
      duration: 214, plain_lyrics: lyrics, synced_lyrics: nil, instrumental: false
    )
  end
end

class LyricPageCreationTest < LyricPageCreationTestCase
  test "valid token atomically creates lyric and records private demand" do
    operation = build_operation

    assert_difference([ "Lyric.count", "Song.count" ], 1) do
      assert operation.save
    end

    assert_sourced_lyric(operation.lyric)
  end

  test "repeat generation reuses the song and keeps counting demand" do
    first = build_operation
    assert first.save
    original_song = first.lyric.song.reload

    travel 1.hour do
      second = repeat_generation
      assert_second_print(second.lyric.song.reload, original_song)

      repeat_generation
      assert_equal 3, original_song.reload.print_page_count
    end
  end

  test "concurrent generation reuses the song and increments demand safely" do
    operations = 2.times.map { build_operation }
    results = save_concurrently(operations)

    assert_equal [ true, true ], results
    assert_equal 1, Song.count
    assert_equal 2, Lyric.count
    assert_equal 2, Song.first.print_page_count
  end

  private

  def assert_sourced_lyric(lyric)
    song = lyric.song
    assert_equal "Edited title", lyric.title
    assert_equal "Edited artist", lyric.artist
    assert_equal "The Kiss", song.title
    assert_equal "Judee Sill", song.artist
    assert_equal "https://lrclib.net/api/get/42", lyric.source_url
    assert_equal 1, song.print_page_count
    assert song.last_verified_at
  end

  def assert_second_print(song, original_song)
    assert_equal 2, song.print_page_count
    assert_equal original_song.updated_at, song.updated_at
    assert_operator song.last_verified_at, :>, original_song.last_verified_at
  end

  def repeat_generation
    operation = build_operation
    assert_no_difference("Song.count") { assert operation.save }
    operation
  end

  def save_when_ready(operation, ready, start)
    Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        ready << true
        start.pop
        operation.save
      end
    end
  end

  def save_concurrently(operations)
    ready = Queue.new
    start = Queue.new

    threads = operations.map do |operation|
      save_when_ready(operation, ready, start)
    end

    operations.size.times { ready.pop }
    operations.size.times { start << true }
    threads.map(&:value)
  end
end

class InvalidLyricPageCreationTest < LyricPageCreationTestCase
  test "invalid token safely degrades to manual creation" do
    operation = LyricPageCreation.new(
      attributes: { title: "Manual", artist: "Person", lyrics: "My own line",
        source_url: "https://lrclib.net/api/get/999" },
      catalog_token: "forged"
    )

    assert_no_difference("Song.count") do
      assert_difference("Lyric.count", 1) { assert operation.save }
    end
    assert_nil operation.lyric.song
    assert_nil operation.lyric.source_url
  end

  test "invalid lyric rolls back song promotion" do
    operation = build_operation(lyrics: " ")

    assert_no_difference([ "Lyric.count", "Song.count" ]) do
      refute operation.save
    end
    assert_includes operation.lyric.errors[:lyrics], "can't be blank"
  end
end
