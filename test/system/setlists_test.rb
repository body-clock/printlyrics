require "application_system_test_case"

module SetlistAnalytics
  private

  def capture_analytics
    inject_on_new_document(<<~JS)
      window.umami = { track: (build) => {
        const calls = JSON.parse(sessionStorage.getItem("test:calls") || "[]")
        calls.push(build({ url: location.href, title: document.title, referrer: document.referrer }))
        sessionStorage.setItem("test:calls", JSON.stringify(calls))
      } }
    JS
  end

  def assert_reported_without_details
    raw = page.evaluate_script("sessionStorage.getItem('test:calls')")
    calls = JSON.parse(raw)
    find_call = ->(name) { calls.find { |call| call["name"] == name } || flunk("no #{name} in #{raw}") }
    find_call.call("Setlist Link Clicked")
    find_call.call("Setlist Submitted")
    assert_equal({ "setlist_size" => "11-25", "setlist_found" => "most" }, find_call.call("Setlist Matched")["data"])
    assert_equal 1, calls.count { |call| call["name"] == "Setlist Matched" }
    assert_equal %w[choose paste], calls.select { |call| call["name"] == "Setlist Song Fixed" }.map { |call| call.dig("data", "setlist_fix") }
    assert_equal "setlist", find_call.call("Songbook Created").dig("data", "songbook_origin")
    assert_equal "setlist", find_call.call("Songbook Upgrade Shown").dig("data", "upgrade_source")
    assert calls.any? { |call| call["url"].end_with?("/setlists/new") }
    assert calls.any? { |call| call["url"].end_with?("/setlists/:token") }
    setlist = Setlist.sole
    [ setlist.token, setlist.songbook.token, "Hallelujah", "Tune1", "Our own song", "Sing it out" ].each { |detail| assert_not_includes raw, detail }
  end
end

class SetlistsTest < ApplicationSystemTestCase
  include SetlistAnalytics

  test "a pasted list is matched line by line, fixed and offered as one book" do
    with_songbook_checkout do
      with_lrc_lib_client(catalog) do
        capture_analytics
        visit root_path
        click_link "Paste your setlist"
        assert_selector "h1", text: "Paste your setlist"
        shot("new")
        fill_in "One song per line", with: [ "Hallelujah", *(1..11).map { |n| "Tune#{n}" }, "Our own song" ].join("\n")
        click_button "Find these songs"

        assert_selector ".setlist-song.is-pending"
        assert_no_button "Make a songbook with"
        assert_text "12 of 13 songs found", wait: 20
        assert_selector "[role=status]", text: "Finished looking up your songs.", visible: :all
        assert_text "You can add the other 2 for $6.99."
        shot("review")

        within(".is-check") do
          select "Hallelujah — Leonard Cohen"
          click_button "Use this one"
        end
        assert_no_selector ".is-check"
        assert_selector ".setlist-song:first-child:focus", text: "Leonard Cohen"
        within(".is-missing") do
          find("summary", text: "Paste the lyrics instead").click
          fill_in "Lyrics for “Our own song”", with: "Sing it out"
          click_button "Use these lyrics"
        end
        assert_text "13 of 13 songs found"

        click_button "Make a songbook with 10 songs"
        assert_selector "#capacity-heading", text: "We found 13 of your 13 songs"
        assert_button "Add 3 songs for $6.99"
        shot("offer")
        assert_reported_without_details
      end
    end
  end

  test "an outage pauses the list, and the retry finishes it" do
    source = catalog
    source.offline = true
    capture_analytics
    with_lrc_lib_client(source) do
      visit new_setlist_path
      fill_in "One song per line", with: "Tune1\nTune2\nTune3\nTune4\nTune5"
      click_button "Find these songs"
      assert_button "Try again", wait: 10
      assert_selector ".is-pending", count: 5
      assert_includes page.evaluate_script("sessionStorage.getItem('test:calls')"), "Setlist Lookup Paused"
      source.offline = false
      click_button "Try again"
      assert_text "5 of 5 songs found", wait: 10
      assert_no_button "Try again"

      # A reworded line goes back through the same lookup.
      within(all(".setlist-song").first) do
        find("summary", text: "Change").click
        fill_in "Search with different words", with: "Tune9"
        click_button "Search"
      end
      assert_selector ".setlist-song:first-child.is-matched", text: "Singer9"
    end
  end

  test "the review fits a phone" do
    with_songbook_checkout do
      with_lrc_lib_client(catalog) do
        page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
          width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
        visit new_setlist_path
        shot("phone-new")
        fill_in "One song per line", with: "Hallelujah\nTune1\nMissing #{"W" * 120}\nTune2"
        click_button "Find these songs"
        assert_text "3 of 4 songs found", wait: 10
        assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
        short = page.evaluate_script(<<~JS)
          [...document.querySelectorAll(".setlist-shell :is(button, select, summary, input:not([type=hidden]), a)")]
            .filter(node => node.checkVisibility() && node.getBoundingClientRect().height < 44)
            .map(node => `${node.textContent.trim()} ${node.getBoundingClientRect().height}`)
        JS
        assert_empty short
        shot("phone-review")
      end
    end
  end

  private

  def catalog
    FakeSongCatalog.new([ "Hallelujah", "Jeff Buckley" ], [ "Hallelujah", "Leonard Cohen" ],
      *(1..12).map { |n| [ "Tune#{n}", "Singer#{n}" ] })
  end

  def shot(name)
    return unless ENV["SETLIST_SHOTS"]

    width = page.evaluate_script("window.innerWidth")
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height: 1500, deviceScaleFactor: 1, mobile: width < 500)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(File.join(ENV["SETLIST_SHOTS"], "#{name}.png"))
  end
end
