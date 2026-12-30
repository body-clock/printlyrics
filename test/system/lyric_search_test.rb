require "application_system_test_case"

class LyricSearchTest < ApplicationSystemTestCase
  test "opening and closing a full list keeps the page still on a phone" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 664, deviceScaleFactor: 1, mobile: true)
    visit root_path
    positions = entry_positions
    search_and_check_positions(positions)
    find(".search-results-close").send_keys(:escape)
    assert_selector "#query:focus"
    assert_selector "#lyric_lyrics"
    assert_equal positions, entry_positions
  end

  test "with reduced motion paste lyrics immediately focuses the restored draft" do
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia",
      features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    visit root_path
    fill_in "Lyrics", with: "The first line of a draft"
    search_and_check_positions(entry_positions)
    assert_no_entry_animation("#song-search-results")
    click_link "Paste lyrics"
    assert_selector "#lyric_lyrics:focus"
    assert_no_entry_animation(".manual-entry")
    assert_field "Lyrics", with: "The first line of a draft"
  end

  test "an unavailable search still offers manual entry in the same space" do
    visit root_path
    positions = entry_positions
    client = FakeSongCatalog.new
    client.offline = true
    with_lrc_lib_client(client) { search }
    assert_selector "#song-search-results [role=alert]"
    assert_equal positions, entry_positions
    click_link "Paste lyrics"
    assert_selector "#lyric_lyrics:focus"
  end

  private

  def assert_no_entry_animation(selector)
    assert_equal "none", find(selector).evaluate_script("getComputedStyle(this).animationName")
  end

  def search_and_check_positions(positions)
    client = FakeSongCatalog.new(*(1..5).map { |i| [ "Winter Road", "Singer #{i}" ] })
    with_lrc_lib_client(client) { search }
    assert_selector ".search-result", count: 5
    assert_link "Paste lyrics"
    assert_no_selector "#lyric_lyrics"
    assert_equal positions, entry_positions
  end

  def search
    fill_in "query", with: "Winter Road"
    click_button "Search"
    assert_selector "#song-search-results:focus"
  end

  def entry_positions
    page.evaluate_script(<<~JS)
      ["#query", ".tool-explainer"].map(selector => document.querySelector(selector).getBoundingClientRect().top)
    JS
  end
end
