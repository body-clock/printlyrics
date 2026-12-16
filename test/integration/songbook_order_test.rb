require "test_helper"

class SongbookOrderTest < ActionDispatch::IntegrationTest
  setup do
    @first, @middle, @last = %w[First Middle Last].map { |title| Lyric.create!(title:, lyrics: "A line") }
    @book = Songbook.start_with(@first, @middle, @last)
  end

  test "swapping neighbours keeps each layout and works across gaps left by removal" do
    @book.remove!(@middle)
    @book.entries.last.update!(size: "xl", columns: 2, best_fit: false)
    swap(@first, @last)

    assert_response :no_content
    assert_equal [ [ @last.id, "xl", 2, false ], [ @first.id, "m", 1, true ] ],
      @book.entries.reload.pluck(:lyric_id, :size, :columns, :best_fit)
    @book.append!(@middle)
    assert_equal [ @last, @first, @middle ], @book.lyrics.reload.to_a
  end

  test "a stale, unrelated or invalid pair cannot reorder the book" do
    other = Lyric.create!(lyrics: "Other song")
    Songbook.start_with(other)
    [ [ @first, @last ], [ @first, other ], [ other, @first ], [ @middle, @first ], [ @first, @first ] ].each do |pair|
      swap(*pair)
      assert_response :conflict
    end
    assert_equal [ @first, @middle, @last ], @book.lyrics.reload.to_a
  end

  test "expired books cannot be reordered" do
    @book.update!(expires_at: 1.minute.ago)
    swap(@first, @middle)
    assert_response :not_found
    assert_equal [ @first, @middle, @last ], @book.lyrics.reload.to_a
  end

  private

  def swap(first, second)
    patch songbook_order_path(@book), params: { first_token: first.token, second_token: second.token }, as: :json
  end
end
