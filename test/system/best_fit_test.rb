require "application_system_test_case"

class BestFitTest < ApplicationSystemTestCase
  test "best fit follows the size, respects manual overrides and survives reload" do
    lyric = Lyric.create!(lyrics: lines(32))
    visit lyric_path(lyric)
    assert_selector "button[aria-pressed=true]", text: "Best fit"
    assert_selector ".paper.size-m .cols-1", count: 1
    click_button "XL"
    assert_selector ".paper.size-xl .cols-2", count: 1
    assert_selector "button[aria-pressed=true]", text: "Best fit"

    visit lyric_path(lyric)
    assert_selector "button[aria-pressed=true]", text: "Best fit"
    assert_selector ".paper.size-xl .cols-2", count: 1
    click_button "1"
    assert_selector ".paper.size-xl .cols-1", count: 2
    visit lyric_path(lyric)
    assert_selector ".paper.size-xl .cols-1", count: 2
    assert_selector "[data-preview-value='1'][aria-pressed=true]"
    click_button "2"
    click_button "S"
    assert_selector ".paper.size-s .cols-2", count: 1
    visit lyric_path(lyric)
    assert_selector ".paper.size-s .cols-2", count: 1
    assert_selector "[data-preview-value='2'][aria-pressed=true]"

    click_button "Best fit"
    assert_selector ".paper.size-s .cols-1", count: 1
    visit lyric_path(lyric)
    assert_selector ".paper.size-s .cols-1", count: 1
    assert_selector "button[aria-pressed=true]", text: "Best fit"
  end

  test "a continuous block splits evenly at source lines and the skip link stays off paper" do
    text = lines(52)
    visit lyric_path(Lyric.create!(lyrics: text))
    assert_selector "a.skip-link", visible: :all
    click_button "2"
    assert_equal [ 26, 26 ], all(".lyric-column").map { |col| col.text.lines.count }
    assert_equal text, all(".lyric-column").map(&:text).join("\n")
    click_button "1"
    assert_selector ".paper", count: 2
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    assert_equal "none", page.evaluate_script('getComputedStyle(document.querySelector(".skip-link")).display')
  end

  test "a whole book can choose different columns per song and keep a manual override" do
    first = Lyric.create!(title: "Long", lyrics: lines(52))
    second = Lyric.create!(title: "Short", lyrics: lines(12))
    book = Songbook.start_with(first, second)
    book.upgrade!
    visit songbook_path(book)
    assert_selector "#songbook-format button[aria-pressed=true]", text: "Best fit"
    assert_selector ".songbook-track-format", text: "M · Best fit", count: 2
    assert_selector "#song-#{first.token} .cols-2"
    assert_selector "#song-#{second.token} .cols-1"
    assert_equal %w[2 3], all(".contents-reference").map(&:text)

    find(".songbook-track-link", text: "Long").click
    within(".song-format-dock") { click_button "1" }
    assert_equal %w[2 4], all(".contents-reference").map(&:text)
    assert_no_selector "#songbook-format [data-preview-layout=columns] [aria-pressed=true]"
    assert_selector ".song-format-dock" do
      book.entries.reload.map(&:best_fit?) == [ false, true ]
    end
    visit songbook_path(book)
    assert_selector "#song-#{first.token} .cols-1"
    assert_selector ".songbook-track-format", text: "M · Best fit", count: 1

    within("#songbook-format") { click_button "Best fit" }
    assert_selector "#song-#{first.token} .cols-2"
    assert_selector ".songbook-track-format", text: "M · Best fit", count: 2
  end

  test "the selected mode carries into a new book and the next song" do
    lyric = Lyric.create!(lyrics: lines(52))
    visit lyric_path(lyric)
    assert_selector "button[aria-pressed=true]", text: "Best fit"
    click_button "Start songbook"
    assert_text "Adding to a songbook with 1 song"

    entry = SongbookEntry.find_by!(lyric: lyric)
    assert_predicate entry, :best_fit?
    entry.songbook.append!(Lyric.create!(lyrics: lines(5)))
    assert_predicate entry.songbook.entries.last, :best_fit?
  end

  test "stanza spacing tightens only when it saves a page" do
    visit lyric_path(Lyric.create!(lyrics: Array.new(12, lines(6)).join("\n\n")))
    click_button "2"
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
    click_button "2"
    assert_selector ".paper", count: 2
    assert_equal verses, all(".stanza").map(&:text)
    assert_operator all(".paper").last.all(".stanza").size, :>=, 4
  end

  private

  def lines(count)
    (1..count).map { |i| "Line #{i}" }.join("\n")
  end
end
