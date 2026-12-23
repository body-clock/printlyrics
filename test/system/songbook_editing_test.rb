require "application_system_test_case"

class SongbookEditingTestCase < ApplicationSystemTestCase
  setup do
    @first = Lyric.create!(title: "First song", artist: "Choir", lyrics: "Opening line")
    @second = Lyric.create!(title: "Second song", lyrics: "Closing line")
    @book = Songbook.start_with(@first, @second)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 320, height: 640, deviceScaleFactor: 1, mobile: true)
  end

  private

  def assert_touch_targets(selector)
    assert_selector selector
    assert page.evaluate_script(<<~JS, selector), "Clipped or small tap target: #{selector}"
      Array.from(document.querySelectorAll(arguments[0])).every(element => {
        const box = element.getBoundingClientRect()
        return box.width >= 44 && box.height >= 44 && box.left >= 0 && box.right <= window.innerWidth
      })
    JS
  end
end

class SongbookEditingTest < SongbookEditingTestCase
  test "the list and the current song have distinct, reachable phone controls" do
    visit songbook_path(@book)
    assert_button "Edit list"
    assert_no_selector ".song-format-dock, .songbook-track-remove"
    assert_touch_targets ".songbook-format button, .songbook-track-link, .songbook-edit, .control-bar :is(a, button)"

    enlarge_second_song
    check_navigation_between_songs
    check_list_after_edit
  end

  test "keyboard moves update the list, contents and sheets, including after reopening" do
    @book.upgrade!
    @book.entries.last.update!(size: "l")
    visit songbook_path(@book)
    move_second_song_up
    check_reordered_preview
    visit songbook_path(@book)
    assert_selector ".songbook-track:first-child", text: "Second song"
    assert_selector ".songbook-contents li:first-child", text: "Second song"
  end

  private

  def enlarge_second_song
    find(".songbook-track-link", text: "Second song").click
    assert_selector ".song-format-dock-title", text: /Song 2 of 2\s+Second song/
    assert_touch_targets ".song-format-dock :is(button, a)"
    assert_selector "button[aria-label='Next song']:disabled"
    within(".song-format-dock") { click_button "XL" }
    assert_selector "#song-#{@second.token}.size-xl"
  end

  def check_navigation_between_songs
    find("button[aria-label='Previous song']").click
    assert_selector ".song-format-dock-title", text: "First song"
    assert_selector "button[aria-label='Previous song']:disabled"
    find("button[aria-label='Next song']").click
    assert_selector ".song-format-dock button[aria-pressed=true]", text: "XL"
  end

  def check_list_after_edit
    click_link "All songs"
    assert_no_selector ".song-format-dock"
    assert_selector ".songbook-track:last-child", text: "XL · Best fit"
    assert_selector "#song-#{@first.token}.size-m"
  end

  def move_second_song_up
    click_button "Edit list"
    assert_touch_targets ".songbook-track-actions button"
    assert_selector "button[aria-label='Move First song up']:disabled"
    find("button[aria-label='Move Second song up']").send_keys(:space)
    assert_selector ".songbook-track:first-child", text: "Second song"
    assert_selector "button[aria-label='Move Second song up']:disabled"
    assert_selector ".songbook-track:first-child .songbook-track-number", exact_text: "1"
  end

  def check_reordered_preview
    click_button "Done"
    assert_selector ".songbook-contents li:first-child", text: "Second song"
    assert_equal [ "Second song", "First song" ], all(".paper[id] h1").map(&:text)
    click_link "Preview"
    assert_no_selector ".song-format-dock"
    find(".songbook-track:first-child a").click
    assert_selector ".song-format-dock-title", text: /Song 1 of 2\s+Second song/
    assert_selector ".song-format-dock button[aria-pressed=true]", exact_text: "L"
  end
end

class SongbookContinuationTest < SongbookEditingTestCase
  test "shortening a song while on its continuation keeps the controls on that song" do
    open_first_song_continuation
    within(".song-format-dock") { click_button "2" }
    assert_selector ".songbook-page-number", count: 3
    assert_selector ".song-format-dock-title", text: "First song"
    assert_selector ".songbook-contents li:last-child .contents-reference", text: "3"
    within(".song-format-dock") { click_button "S" }
    assert_selector "#song-#{@first.token}.size-s .cols-2"
    assert_selector "#song-#{@second.token}.size-m .cols-1"
  end

  test "a conflicting move leaves the displayed book intact and explains the failure" do
    visit songbook_path(@book)
    click_button "Edit list"
    @book.swap_neighbors!(@first.token, @second.token)
    find("button[aria-label='Move First song down']").click
    assert_text "Couldn’t save the order"
    assert_selector ".songbook-track:first-child", text: "First song"
    assert_equal [ "First song", "Second song" ], all(".paper[id] h1").map(&:text)
  end

  test "canceling removal keeps the song and confirming removes only that song" do
    visit songbook_path(@book)
    click_button "Edit list"
    dismiss_confirm(/Second song/) { find("button[aria-label='Remove Second song from this songbook']").click }
    assert_selector ".songbook-track", count: 2
    accept_confirm(/Second song/) { find("button[aria-label='Remove Second song from this songbook']").click }
    assert_selector ".songbook-track", count: 1, text: "First song"
    assert_selector ".paper", count: 1
    assert Lyric.exists?(@second.id)
  end

  private

  def open_first_song_continuation
    @first.update!(lyrics: (1..52).map { |line| "Line #{line}" }.join("\n"))
    @book.entries.first.update!(best_fit: false)
    @book.upgrade!
    visit songbook_path(@book)
    assert_selector ".songbook-page-number", count: 4
    page.execute_script("document.querySelectorAll('.paper[data-preview-song-token]')[1].scrollIntoView()")
    assert_selector ".song-format-dock-title", text: "First song"
  end
end
