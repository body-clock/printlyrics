require "application_system_test_case"
require "base64"

class SongbookContentsTest < ApplicationSystemTestCase
  test "free books keep the original sheets and marks" do
    book = Songbook.start_with(Lyric.create!(lyrics: "First"), Lyric.create!(lyrics: "Second"))
    visit songbook_path(book)
    assert_selector ".paper .sheet-mark", count: 2
    assert_no_selector ".songbook-contents, .songbook-page-number"
  end

  test "page references follow split stanzas, layout changes and a return to the book" do
    lines = 52.times.map { |i| "Verse line #{i + 1}" }
    book = upgraded_book
    first = Lyric.create!(title: "A winter morning", artist: "The choir", lyrics: lines.join("\n"))
    book.append!(first, layout: { columns: 1, best_fit: false })
    book.append!(Lyric.create!(title: "The next song", lyrics: "A short refrain"))
    visit songbook_path(book)

    assert_initial_contents(first, lines)

    switch_to_two_columns

    check_restored_book(book)
  end

  test "one hundred songs paginate their full titles and artists across contents sheets and print in order" do
    book = upgraded_book
    long_title = "W" * 200
    fill_book(book, long_title)
    open_full_book_on_phone(book, long_title)
    count = all(".songbook-contents", minimum: 2).size
    assert_numbered_sheets(count)
    assert_full_book_print(count)
  end

  private

  def upgraded_book
    book = Songbook.create!
    book.upgrade!
    book
  end

  def page_references
    page.evaluate_script("Array.from(document.querySelectorAll('.contents-reference'), node => Number(node.textContent))")
  end

  def assert_sheets_fit
    assert page.evaluate_script(<<~JS)
      [...document.querySelectorAll(".songbook-contents ol, .lyric-column, .lyric-header")].every(node =>
        node.scrollHeight <= node.clientHeight + 1 && node.scrollWidth <= node.clientWidth + 1
      )
    JS
  end

  def assert_pdf_pages(expected)
    pdf = page.driver.browser.execute_cdp("Page.printToPDF", preferCSSPageSize: true, displayHeaderFooter: false)
    bytes = Base64.strict_decode64(pdf.fetch("data"))
    assert bytes.start_with?("%PDF-")
    assert_equal expected, bytes.scan(%r{/Type\s*/Page\b}).length
  end

  def assert_initial_contents(first, lines)
    assert_selector ".songbook-contents h1", text: "Contents", count: 1
    assert_selector ".songbook-contents li", text: "A winter morning The choir"
    assert_selector "#song-#{first.token} .stanza", text: "Verse line 1"
    assert_equal [ 2, 4 ], page_references
    assert_equal lines, all(".paper[data-preview-song-token='#{first.token}'] .stanza").flat_map { |node| node.text.split("\n") }
    assert_no_selector ".sheet-mark"
  end

  def switch_to_two_columns
    within "#songbook-format" do
      find("[data-preview-layout='columns'] [data-preview-value='2']").click
    end
    assert_equal [ 2, 3 ], page_references
    assert_selector ".page-summary", text: "3 pages"
    assert_pdf_pages 3
  end

  def check_restored_book(book)
    find(".control-bar a[href*='songbook=']").click
    assert_current_path root_path(songbook: book.token)
    go_back
    assert_selector ".paper .lyrics.cols-2", count: 2
    assert_equal [ 2, 3 ], page_references
    assert_selector ".songbook-page-number", count: 3
  end

  def fill_book(book, long_title)
    100.times do |i|
      book.append!(Lyric.create!(title: i == 1 ? long_title : "Winter song #{i + 1}",
        artist: "Singers", lyrics: "A winter line"))
    end
  end

  def open_full_book_on_phone(book, long_title)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    visit songbook_path(book)
    assert_selector ".songbook-contents li", count: 100
    assert_selector ".songbook-contents li", text: long_title
  end

  def assert_numbered_sheets(count)
    assert_equal ((count + 1)..(count + 100)).to_a, page_references
    assert_equal (1..(count + 100)).to_a, page.evaluate_script(
      "Array.from(document.querySelectorAll('.songbook-page-number'), node => Number(node.textContent))"
    )
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    assert_sheets_fit
  end

  def assert_full_book_print(count)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    assert_no_selector ".songbook-binder, .song-format-dock, .control-bar"
    assert_sheets_fit
    assert_pdf_pages count + 100
  end
end
