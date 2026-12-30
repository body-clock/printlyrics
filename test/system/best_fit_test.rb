require "application_system_test_case"

class BestFitTestCase < ApplicationSystemTestCase
  private

  def lines(count)
    (1..count).map { |i| "Line #{i}" }.join("\n")
  end
end

class BestFitTest < BestFitTestCase
  test "best fit follows the size, respects manual overrides and survives reload" do
    lyric = Lyric.create!(lyrics: lines(32))
    check_best_fit_when_enlarged(lyric)

    choose_one_column(lyric)
    choose_two_columns(lyric)

    restore_best_fit(lyric)
  end

  test "a manual column choice stays with its sheet and new sheets start on Auto" do
    first = Lyric.create!(lyrics: lines(8))
    visit lyric_path(first)
    click_button "Two"
    click_button "L"

    visit lyric_path(Lyric.create!(lyrics: lines(10)))
    assert_selector "button[aria-pressed=true]", text: "Auto"
    assert_selector ".paper.size-l .cols-1"

    visit lyric_path(first)
    assert_selector "button[aria-pressed=true]", text: "Two"
    assert_selector ".paper.size-l .cols-2"
  end

  test "a continuous block splits evenly at source lines and the skip link stays off paper" do
    text = lines(52)
    visit lyric_path(Lyric.create!(lyrics: text))
    assert_selector "a.skip-link", visible: :all
    click_button "Two"
    assert_equal [ 26, 26 ], all(".lyric-column").map { |col| col.text.lines.count }
    assert_equal text, all(".lyric-column").map(&:text).join("\n")
    click_button "One"
    assert_selector ".paper", count: 2
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    assert_equal "none", page.evaluate_script('getComputedStyle(document.querySelector(".skip-link")).display')
  end

  private

  def check_best_fit_when_enlarged(lyric)
    visit lyric_path(lyric)
    assert_selector "button[aria-pressed=true]", text: "Auto"
    assert_selector ".paper.size-m .cols-1", count: 1
    click_button "XL"
    assert_selector ".paper.size-xl .cols-2", count: 1
    assert_selector "button[aria-pressed=true]", text: "Auto"
  end

  def choose_one_column(lyric)
    visit lyric_path(lyric)
    assert_selector "button[aria-pressed=true]", text: "Auto"
    assert_selector ".paper.size-xl .cols-2", count: 1
    click_button "One"
    assert_selector ".paper.size-xl .cols-1", count: 2
    visit lyric_path(lyric)
    assert_selector ".paper.size-xl .cols-1", count: 2
    assert_selector "[data-preview-value='1'][aria-pressed=true]"
  end

  def choose_two_columns(lyric)
    click_button "Two"
    click_button "S"
    assert_selector ".paper.size-s .cols-2", count: 1
    visit lyric_path(lyric)
    assert_selector ".paper.size-s .cols-2", count: 1
    assert_selector "[data-preview-value='2'][aria-pressed=true]"
  end

  def restore_best_fit(lyric)
    click_button "Auto"
    assert_selector ".paper.size-s .cols-1", count: 1
    visit lyric_path(lyric)
    assert_selector ".paper.size-s .cols-1", count: 1
    assert_selector "button[aria-pressed=true]", text: "Auto"
  end
end

class SongbookBestFitTest < BestFitTestCase
  test "a whole book can choose different columns per song and keep a manual override" do
    first = Lyric.create!(title: "Long", lyrics: lines(52))
    second = Lyric.create!(title: "Short", lyrics: lines(12))
    book = Songbook.start_with(first, second)
    book.upgrade!
    check_mixed_column_counts(book, first, second)

    override_long_song(book)
    check_saved_override(book, first)

    restore_whole_book(first)
  end

  test "the selected mode carries into a new book and the next song" do
    lyric = Lyric.create!(lyrics: lines(52))
    visit lyric_path(lyric)
    assert_selector "button[aria-pressed=true]", text: "Auto"
    click_button "Start songbook"
    assert_text "Adding to a songbook with 1 song"

    entry = SongbookEntry.find_by!(lyric: lyric)
    assert_predicate entry, :best_fit?
    entry.songbook.append!(Lyric.create!(lyrics: lines(5)))
    assert_predicate entry.songbook.entries.last, :best_fit?
  end

  private

  def check_mixed_column_counts(book, first, second)
    visit songbook_path(book)
    assert_selector "#songbook-format button[aria-pressed=true]", text: "Auto"
    assert_selector ".songbook-track-format", text: "M · Auto", count: 2
    assert_selector "#song-#{first.token} .cols-2"
    assert_selector "#song-#{second.token} .cols-1"
    assert_page_references %w[2 3]
  end

  def assert_page_references(expected)
    # Repagination can finish after the column button returns.
    assert_selector ".songbook-contents" do |contents|
      contents.all(".contents-reference").map(&:text) == expected
    end
  end

  def override_long_song(book)
    find(".songbook-track-link", text: "Long").click
    within(".song-format-dock") { click_button "One" }
    assert_page_references %w[2 4]
    assert_no_selector "#songbook-format [data-preview-layout=columns] [aria-pressed=true]"
    assert_selector ".song-format-dock" do
      book.entries.reload.map(&:best_fit?) == [ false, true ]
    end
  end

  def check_saved_override(book, first)
    visit songbook_path(book)
    assert_selector "#song-#{first.token} .cols-1"
    assert_selector ".songbook-track-format", text: "M · Auto", count: 1
  end

  def restore_whole_book(first)
    within("#songbook-format") { click_button "Auto" }
    assert_selector "#song-#{first.token} .cols-2"
    assert_selector ".songbook-track-format", text: "M · Auto", count: 2
  end
end

class BestFitPaginationTest < BestFitTestCase
  test "stanza spacing tightens only when it saves a page" do
    visit lyric_path(Lyric.create!(lyrics: Array.new(12, lines(6)).join("\n\n")))
    click_button "Two"
    assert_selector ".paper", count: 1
    assert_selector ".cols-2.is-compact"
    assert_equal [ 6, 6 ], all(".lyric-column").map { |col| col.all(".stanza").size }
    click_button "S"
    assert_selector ".paper.size-s .cols-2"
    assert_no_selector ".is-compact"
  end

  test "pagination distributes a short final verse across the available sheets" do
    verses = 11.times.map { |n| "Verse #{n}\n#{lines(6)}" }
    visit lyric_path(Lyric.create!(lyrics: verses.join("\n\n")))
    click_button "Two"
    assert_selector ".paper", count: 2
    assert_equal verses, all(".stanza").map(&:text)
    assert_operator all(".paper").last.all(".stanza").size, :>=, 4
  end
end
