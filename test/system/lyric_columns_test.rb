require "application_system_test_case"

class LyricColumnsTestCase < ApplicationSystemTestCase
  private

  def preview_in_columns(verses)
    visit lyric_path(Lyric.create!(lyrics: verses.join("\n\n")))
    assert_no_selector ".is-unpaginated"
    find("[data-preview-layout='columns'] [data-preview-value='2']").click
    assert_selector ".cols-2"
  end

  def assert_columns_fit
    assert page.evaluate_script(<<~JS)
      [...document.querySelectorAll(".lyric-column")].every(column =>
        column.scrollHeight <= column.clientHeight + 1 && column.scrollWidth <= column.clientWidth + 1
      )
    JS
  end

  def printed_stanzas
    page.evaluate_script('Array.from(document.querySelectorAll(".lyric-column"), c => Array.from(c.children, s => s.textContent))')
  end

  def column_widths
    page.evaluate_script('Array.from(document.querySelectorAll(".lyric-column"), c => c.clientWidth)')
  end

  def stanza_rows
    page.evaluate_script('Array.from(document.querySelectorAll(".stanza"), s => Math.round(s.offsetHeight / parseFloat(getComputedStyle(s).lineHeight)))')
  end
end

class LyricColumnsTest < LyricColumnsTestCase
  MEASURE_LONG_LINE = <<~JS.freeze
    (() => {
      const stanza = document.querySelector(".stanza")
      const probe = document.createElement("span")
      probe.style.whiteSpace = "nowrap"
      stanza.append(probe)
      probe.textContent = "i".repeat(100)
      const letterWidth = probe.offsetWidth / 100
      return "i".repeat(Math.ceil((stanza.clientWidth + 1) / letterWidth))
    })()
  JS

  test "short songs balance by stanza height and preserve the original line breaks" do
    verses = [ "One\nTwo\nThree\nFour\nFive", "Six\nSeven", "Eight\nNine" ]
    preview_in_columns(verses)

    assert_equal [ [ verses.first ], verses.drop(1) ], printed_stanzas
    assert_equal column_widths.first, column_widths.last
    find("[data-preview-layout='columns'] [data-preview-value='1']").click
    assert_equal [ verses ], printed_stanzas
  end

  test "the longer lines can borrow width from either side without changing the print layout" do
    # Use the actual serif font on this machine to find a line just over half the measure.
    preview_in_columns([ "Left", "Right" ])
    line = page.evaluate_script(MEASURE_LONG_LINE)

    # When both sides need a few extra pixels, reduce the gutter instead.
    preview_in_columns([ line, line ])
    assert_equal [ 1, 1 ], stanza_rows
    assert_equal column_widths.first, column_widths.last
    assert_selector ".cols-2.is-narrow"

    [ [ line, "Short" ], [ "Short", line ] ].each do |verses|
      assert_borrowed_width(verses, line)
    end
  end

  private

  def assert_print_layout(widths, verses)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    assert_equal widths, column_widths
    assert_equal verses, printed_stanzas.flatten
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "screen")
  end

  def assert_borrowed_width(verses, line)
    preview_in_columns(verses)
    widths = column_widths
    assert_operator widths[verses.index(line)], :>, widths[verses.index("Short")]
    assert_operator widths.max, :<=, widths.sum * 0.54 + 1
    assert_equal [ 1, 1 ], stanza_rows
    assert_print_layout(widths, verses)
  end
end

class LyricWrappingTest < LyricColumnsTestCase
  CHECK_HANGING_INDENT = <<~JS.freeze
    (() => {
      const [first, next] = document.querySelectorAll(".lyric-line")
      const range = document.createRange()
      range.selectNodeContents(first)
      const [start, continuation] = range.getClientRects()
      range.selectNodeContents(next)
      return continuation.left > start.left && range.getClientRects()[0].left === start.left
    })()
  JS

  WORD_POSITIONS = <<~JS.freeze
    Array.from(this.textContent.matchAll(/\\S+/g), word => {
      const range = document.createRange()
      range.setStart(this.firstChild, word.index)
      range.setEnd(this.firstChild, word.index + word[0].length)
      return range.getBoundingClientRect().top
    })
  JS

  test "wrapped lyrics indent only continuation rows and never clip across sheets" do
    lines = 42.times.map { |i| "Line #{i} " + "rolling along the river bank " * 2 + "today" }
    preview_in_columns([ lines.join("\n") ])
    assert_selector ".paper", minimum: 2
    assert_equal lines, printed_stanzas.flatten.flat_map(&:lines).map(&:chomp)
    assert_columns_fit
    assert page.evaluate_script(CHECK_HANGING_INDENT)
  end

  test "a single lyric longer than a column still prints in full" do
    line = "W" * 2_500
    preview_in_columns([ line ])

    assert_selector ".paper", minimum: 2
    assert_equal line, printed_stanzas.flatten.join
    assert_columns_fit
  end

  test "an unavoidable wrap shares the words across both rows" do
    text = Array.new(13, "home").join(" ")
    preview_in_columns([ text, text ])
    # A browser can report trailing whitespace as its own rectangle. Count
    # the words on each row using their actual positions.
    positions = find(".lyric-line", match: :first).evaluate_script(WORD_POSITIONS)
    assert_equal [ 6, 7 ], positions.tally.values.sort
  end
end
