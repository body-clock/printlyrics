require "application_system_test_case"

module PrintLayoutMeasurements
  private

  def long_lyrics
    36.times.map do |stanza|
      "[Verse #{stanza + 1}]\nThis is a deliberately long line of lyrics for measuring the printed page.\nAnother line stays with its stanza."
    end.join("\n\n")
  end

  PREVIEW_LAYOUT = <<~JS.freeze
    (() => {
      const paper = getComputedStyle(document.querySelector(".paper"))
      const header = getComputedStyle(document.querySelector(".lyric-header"))
      const lyricsElement = document.querySelector(".lyrics")
      const lyrics = getComputedStyle(lyricsElement)

      return {
        columnCount: lyricsElement.children.length,
        columnGap: lyrics.columnGap,
        fontSize: lyrics.fontSize,
        lineHeight: lyrics.lineHeight,
        width: paper.width,
        height: paper.height,
        paddingTop: paper.paddingTop,
        paddingRight: paper.paddingRight,
        paddingBottom: paper.paddingBottom,
        paddingLeft: paper.paddingLeft,
        backgroundColor: paper.backgroundColor,
        color: paper.color,
        headerMarginBottom: header.marginBottom,
        headerPaddingBottom: header.paddingBottom
      }
    })()
  JS

  def preview_layout
    page.evaluate_script(PREVIEW_LAYOUT)
  end

  PRINTED_PAGE_GEOMETRY = <<~JS.freeze
    [...document.querySelectorAll("[data-preview-page]")].map((paper) => {
      const style = getComputedStyle(paper)
      return {
        width: style.width,
        height: style.height,
        padding: [style.paddingTop, style.paddingRight, style.paddingBottom, style.paddingLeft],
        columns: paper.querySelector(".lyrics").children.length
      }
    })
  JS

  def printed_page_geometry
    page.evaluate_script(PRINTED_PAGE_GEOMETRY)
  end
end

class OrganicConversionTestCase < ApplicationSystemTestCase
  include PrintLayoutMeasurements

  private

  def visit_tracked_home
    visit root_path
    install_persistent_analytics_capture
    page.execute_script(analytics_capture_source)
  end

  def install_persistent_analytics_capture
    reset_analytics_capture
    inject_on_new_document(analytics_capture_source)
  end

  def reset_analytics_capture
    page.execute_script("sessionStorage.removeItem('test:umamiCalls')")
    page.execute_script("window.__analyticsOrder = []")
  end

  # The tracker runs the payload function against the properties it collected
  # and sends the result, so the stub hands it the same document values a real
  # tracker would. On a saved page those are the share token and the song title
  # that the redaction exists to replace. The stub keeps two views: the raw
  # payloads survive navigation in sessionStorage, and the ordered entries let a
  # test compare an event with the native print call.
  def analytics_capture_source
    <<~JS
      window.__analyticsOrder = []
      window.umami = {
        track: (name) => {
          const payload = typeof name === "function"
            ? name({
                website: "test-website",
                hostname: location.hostname,
                language: "en-US",
                screen: `${screen.width}x${screen.height}`,
                title: document.title,
                url: location.href,
                referrer: document.referrer
              })
            : name
          const key = "test:umamiCalls"
          const calls = JSON.parse(sessionStorage.getItem(key) || "[]")
          calls.push(payload)
          sessionStorage.setItem(key, JSON.stringify(calls))

          const entry = { ...payload, name: payload.name || "pageview" }
          window.__analyticsOrder.push(entry)
          return entry
        }
      }
    JS
  end

  def analytics_order
    page.evaluate_script("window.__analyticsOrder || []")
  end

  def stub_native_print
    page.execute_script(<<~JS)
      window.print = () => window.__analyticsOrder.push({ name: "print" })
    JS
  end

  def captured_umami_payloads
    JSON.parse(page.evaluate_script("sessionStorage.getItem('test:umamiCalls') || '[]'"))
  end

  # The same events with the pageview named and the properties under one key,
  # which keeps the assertions below about event order rather than payload shape.
  def captured_analytics_calls
    captured_umami_payloads.map do |payload|
      [ payload["name"] || "pageview", {
        "url" => payload["url"],
        "title" => payload["title"],
        "referrer" => payload["referrer"],
        "props" => payload["data"] || {}
      } ]
    end
  end

  # The tracker treats a payload with no name as a pageview and the rest as
  # custom events.
  def captured_umami_events
    captured_umami_payloads
      .select { |payload| payload["name"] }
      .map { |payload| [ payload["name"], payload ] }
  end

  def created_songbook_calls
    analytics_calls_named("Songbook Created")
  end

  # A frame reports its outcome once Turbo has finished rendering it, which can
  # be a repaint later than the text the assertions wait for, so the report is
  # waited for rather than assumed to have already happened.
  def wait_for_analytics_event(name)
    deadline = Time.now + Capybara.default_max_wait_time

    until analytics_calls_named(name).any?
      flunk "no #{name} call arrived" if Time.now > deadline
      sleep 0.05
    end
  end

  def analytics_calls_named(name)
    captured_analytics_calls.select { |call| call[0] == name }
  end

  # The same wait for a reading only this site's own service receives: an offer
  # reports on the load that follows a Turbo visit, and the driver's own wait
  # covers the document's load rather than Turbo's render of it.
  def wait_for_umami_events(name, count: 1)
    deadline = Time.now + Capybara.default_max_wait_time

    until umami_events_named(name).size >= count
      flunk "fewer than #{count} #{name} events arrived" if Time.now > deadline
      sleep 0.05
    end

    umami_events_named(name)
  end

  def umami_events_named(name)
    captured_umami_events.select { |event| event.first == name }
  end
end

class OrganicConversionTest < OrganicConversionTestCase
  test "manual entry preview mirrors the printed page across viewport sizes" do
    open_on_phone
    submit_practice_song

    check_two_column_preview

    print_layout = check_mobile_layout
    assert_sheet_fits_phone

    assert_desktop_layout(print_layout)

    assert_manual_print_events
  end

  private

  def open_on_phone
    page.current_window.resize_to(390, 844)

    visit root_path
    install_persistent_analytics_capture
    # The manual form reports its attempt in the document it is submitted from,
    # so the capture has to be live here as well as in the page that follows.
    page.execute_script(analytics_capture_source)
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"),
      :<=, page.evaluate_script("window.innerWidth")
  end

  def submit_practice_song
    fill_in "Song title", with: "Practice Song"
    fill_in "Artist", with: "Home Guitarist"
    fill_in "Lyrics", with: "First line\nSecond line"
    click_button "Preview lyric sheet"
  end

  def check_two_column_preview
    assert_text "Practice Song"
    assert_text "Home Guitarist"
    assert_text "First line"
    within(".control-bar") { assert_button "Print" }
    assert_selector "meta[name='robots'][content*='noindex']", visible: false
    find("[data-preview-layout='columns'] [data-preview-value='2']").click
    assert_selector ".lyrics.cols-2"
  end

  def assert_sheet_fits_phone
    assert_operator page.evaluate_script("document.querySelector('.paper').getBoundingClientRect().width"),
      :<=, page.evaluate_script("document.querySelector('.paper-frame').clientWidth")
    assert_operator page.evaluate_script("document.querySelector('.paper').getBoundingClientRect().width"),
      :<=, page.evaluate_script("window.innerWidth")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"),
      :<=, page.evaluate_script("window.innerWidth")
  end

  def assert_manual_print_events
    assert_equal(
      [ "Manual Entry Submitted", "Print Page Generated", "Account Prompt Shown", "Feedback Prompt Shown",
        "Print Dialog Opened" ],
      captured_analytics_calls.map(&:first).reject { |name| name == "pageview" }
    )
  end

  def preview_scale
    page.evaluate_script(
      "document.querySelector('.paper-pages').style.getPropertyValue('--preview-scale')"
    )
  end

  def frame_height
    page.evaluate_script(
      "document.querySelector('.paper-frame').style.height"
    )
  end

  def assert_desktop_layout(print_layout)
    page.current_window.resize_to(1200, 900)

    # Chrome can return from resize_to before the resize handler runs.
    assert_selector ".paper-frame:not([style*='height'])"
    assert_equal print_layout, preview_layout
    assert_equal "", frame_height
    assert_equal "", preview_scale
  end

  def simulate_print
    page.execute_script("window.dispatchEvent(new Event('beforeprint'))")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    print_layout = preview_layout
    page.execute_script("window.dispatchEvent(new Event('resize'))")
    print_layout
  ensure
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "screen")
    page.execute_script("window.dispatchEvent(new Event('afterprint'))")
  end

  def assert_mobile_layout(screen_layout, print_layout, mobile_preview_scale, mobile_preview_height)
    assert_not_empty mobile_preview_scale
    assert_equal 2, screen_layout.fetch("columnCount")
    assert_equal print_layout, screen_layout
    assert_equal mobile_preview_scale, preview_scale
    assert_equal mobile_preview_height, frame_height
  end

  def check_mobile_layout
    screen_layout = preview_layout
    mobile_preview_scale = preview_scale
    mobile_preview_height = frame_height

    print_layout = simulate_print
    page.evaluate_async_script("requestAnimationFrame(arguments[0])")

    assert_mobile_layout(screen_layout, print_layout, mobile_preview_scale, mobile_preview_height)
    print_layout
  end
end

class LongLyricsPrintTest < OrganicConversionTestCase
  test "long lyrics are split into the same visible sheets that are printed" do
    preview_long_song(long_lyrics)
    screen_pages = printed_page_geometry

    assert_print_geometry(screen_pages)

    find("[data-preview-layout='columns'] [data-preview-value='2']").click
    assert_operator all("[data-preview-page]").count, :<, screen_pages.length
    assert_equal 2, page.evaluate_script(
      "document.querySelector('[data-preview-page] .lyrics').children.length"
    )
  end

  private

  def preview_long_song(lyrics)
    visit root_path
    fill_in "Song title", with: "A Long Song"
    fill_in "Lyrics", with: lyrics
    click_button "Preview lyric sheet"

    assert_selector "[data-preview-page]", minimum: 2
    assert_text(/\d+ pages/)
    assert_selector "[data-preview-value='auto'][aria-pressed=true]"
    click_button "One"
  end

  def assert_print_geometry(screen_pages)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    begin
      assert_equal screen_pages, printed_page_geometry
    ensure
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "screen")
    end
  end
end

class SearchSelectionTest < OrganicConversionTestCase
  test "search selection loads editable lyrics without publishing it" do
    lookup_started = Queue.new
    allow_lookup_to_finish = Queue.new
    client = blocking_client(source_song, lookup_started, allow_lookup_to_finish)

    with_lrc_lib_client(client) do
      search_for_song

      select_while_loading(lookup_started, allow_lookup_to_finish)
      assert_editable_selection

      generate_selected_sheet
    end

    assert_equal 42, Song.last.source_id
  end

  private

  def source_song
    LrcLibResult.new(
      id: 42, title: "The Kiss", artist: "Judee Sill", album: "Heart Food",
      duration: 214, plain_lyrics: "Love, rising", synced_lyrics: nil, instrumental: false
    )
  end

  def blocking_client(result, lookup_started, allow_lookup_to_finish)
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [ result ] }
    client.define_singleton_method(:find) do |_|
      lookup_started << true
      allow_lookup_to_finish.pop
      result
    end
    client
  end

  def search_for_song
    visit_tracked_home
    fill_in "Song title or artist", with: "The Kiss"
    click_button "Search"
    assert_text "1 match found"
  end

  def select_while_loading(lookup_started, allow_lookup_to_finish)
    click_button "The Kiss"
    lookup_started.pop
    begin
      assert_button "Loading lyrics…", disabled: true
    ensure
      allow_lookup_to_finish << true
    end
  end

  def assert_editable_selection
    assert_field "Song title", with: "The Kiss"
    assert_field "Artist", with: "Judee Sill"
    assert_field "Lyrics", with: "Love, rising"
    # Every step of the search reports itself: the attempt, then the match the
    # visitor chose. A search that matched leaves the miss prompt out of the
    # panel, so nothing else arrives.
    assert_equal [ "Song Search Submitted", "Song Result Selected" ],
      captured_umami_events.map(&:first)
  end

  def generate_selected_sheet
    assert_difference([ "Lyric.count", "Song.count" ], 1) do
      click_button "Preview lyric sheet"
      # Wait for the generated page. Asserting the lyric text would not
      # synchronise: it is already on screen in the form's textarea, so this
      # block used to exit and sample the counts while the POST was still in
      # flight. The generated-page key only appears on the new page.
      assert_selector "body[data-generated-page-key]"
    end

    assert_text "Love, rising"
  end
end

class PrintAnalyticsTest < OrganicConversionTestCase
  test "token page analytics redact the token and print event precedes print" do
    generate_test_sheet

    lyric = Lyric.last
    calls = captured_analytics_calls
    assert_redacted_paths(calls)
    assert_metadata_redacted(calls, lyric)

    reset_analytics_capture
    stub_native_print
    within(".control-bar") { click_button "Print" }

    assert_print_order
  end

  test "a print the button did not start still reports the dialog" do
    generate_keyboard_sheet

    reset_analytics_capture

    simulate_browser_print
    page.execute_script("const now = Date.now; Date.now = () => now() + 5000")

    # The control under the paper is the same action, so it reports once more
    # rather than a second event.
    within(".sheet-actions") { click_button "Print this sheet" }
    assert_equal 2, analytics_calls_named("Print Dialog Opened").length
  end

  test "restoring a generated page does not duplicate its generation event" do
    visit root_path
    install_persistent_analytics_capture

    fill_in "Lyrics", with: "Line one"
    click_button "Preview lyric sheet"
    assert_selector "body[data-generated-page-key]"
    generated_path = current_path
    page.execute_script(analytics_capture_source)

    restore_twice(generated_path)

    assert_equal 1, analytics_calls_named("Print Page Generated").length
  end

  private

  def generate_test_sheet
    visit root_path
    install_persistent_analytics_capture

    fill_in "Song title", with: "Test Song"
    fill_in "Artist", with: "Test Artist"
    fill_in "Lyrics", with: "Line one"
    click_button "Preview lyric sheet"
    assert_text "Test Song"
  end

  def assert_redacted_paths(calls)
    generated = calls.find { |call| call[0] == "Print Page Generated" }
    pageview = calls.find { |call| call[0] == "pageview" }
    assert generated
    assert pageview
    assert_equal "/lyrics/:token", URI(pageview.dig(1, "url")).path
    assert_equal "/lyrics/:token", URI(generated.dig(1, "url")).path
  end

  def assert_metadata_redacted(calls, lyric)
    refute_includes calls.to_json, lyric.token
    refute_includes calls.to_json, lyric.title
    refute_includes calls.to_json, lyric.artist
  end

  def assert_print_order
    entries = analytics_order
    print_event_index = entries.index { |entry| entry["name"] == "Print Dialog Opened" }
    native_print_index = entries.index { |entry| entry["name"] == "print" }
    assert print_event_index
    assert native_print_index
    assert_operator print_event_index, :<, native_print_index
    assert_equal "1", entries.dig(print_event_index, "data", "page_count_in_session")
    # A single sheet is not a set print.
    assert_nil entries.index { |entry| entry["name"] == "Songbook Printed" }
  end

  def generate_keyboard_sheet
    visit_tracked_home

    fill_in "Song title", with: "Keyboard Song"
    fill_in "Lyrics", with: "Line one"
    click_button "Preview lyric sheet"
    assert_text "Keyboard Song"
  end

  def simulate_browser_print
    # ⌘P and the browser's menu never reach the button. The browser raises the
    # event for both, which is what the sheet reports from now.
    page.execute_script("window.dispatchEvent(new Event('beforeprint'))")
    assert_equal 1, analytics_calls_named("Print Dialog Opened").length
    page.execute_script("window.dispatchEvent(new Event('afterprint'))")

    # Safari raises the pair again for the same dialog.
    page.execute_script("window.dispatchEvent(new Event('beforeprint'))")
    page.execute_script("window.dispatchEvent(new Event('afterprint'))")
    assert_equal 1, analytics_calls_named("Print Dialog Opened").length
  end

  def restore_twice(generated_path)
    2.times do
      page.execute_script("Turbo.visit('/')")
      assert_selector "h1", text: "Make a lyric sheet"
      page.execute_script("Turbo.visit(#{generated_path.to_json})")
      within(".control-bar") { assert_button "Print" }
    end
  end
end

class EntryAnalyticsTest < OrganicConversionTestCase
  DONATION_URL = "https://donations.example.test/printlyrics"

  test "generating a second sheet in one session records packet intent once" do
    visit root_path
    install_persistent_analytics_capture

    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"
    # The lyric text is already on screen in the form's textarea, so asserting it
    # does not wait for the POST: the paper only exists on the generated page.
    assert_selector ".paper .lyrics", text: "First song line"

    generate_two_more_sheets

    assert_session_counts
  end

  test "the landing URL keeps its campaign parameters for native attribution" do
    inject_on_new_document(analytics_capture_source)
    visit "#{root_path}?utm_source=outreach&utm_campaign=worship_handouts"

    fill_in "Lyrics", with: "A congregation line"
    click_button "Preview lyric sheet"
    assert_text "A congregation line"

    assert_campaign_parameters
    refute_selector "[data-use-case]"
    refute_includes captured_umami_payloads.to_json, "Print Use Case Selected"
  end

  test "Umami records About pageviews and support and outbound clicks" do
    previous_donation_url = Rails.configuration.x.donation_url
    Rails.configuration.x.donation_url = DONATION_URL
    capture_without_leaving_site

    follow_support_and_about_links
    follow_about_links

    assert_about_events
    refute_includes captured_umami_payloads.to_json, DONATION_URL
    refute_includes captured_umami_payloads.to_json, "bodyclock.fm"
  ensure
    Rails.configuration.x.donation_url = previous_donation_url
  end

  test "opening an existing shared page does not record a generation" do
    lyric = Lyric.create!(lyrics: "Shared line")

    visit_tracked_home
    page.execute_script("Turbo.visit(#{lyric_path(lyric).to_json})")
    assert_text "Shared line"

    refute_selector "body[data-generated-page-key]"
    assert_equal [ "pageview" ], analytics_order.map { |entry| entry["name"] }
  end

  private

  def generate_two_more_sheets
    2.times do |index|
      page.execute_script("Turbo.visit('/')")
      assert_selector "h1", text: "Make a lyric sheet"
      fill_in "Lyrics", with: "Later song line #{index}"
      click_button "Preview lyric sheet"
      assert_selector ".paper .lyrics", text: "Later song line #{index}"
    end
  end

  def assert_session_counts
    calls = captured_analytics_calls
    assert_equal(
      [ "1", "2", "3-5" ],
      calls.select { |call| call[0] == "Print Page Generated" }
        .map { |call| call.dig(1, "props", "page_count_in_session") }
    )
    assert_equal 1, calls.count { |call| call[0] == "Second Print Page Generated" }
  end

  def assert_campaign_parameters
    pageview = captured_umami_payloads.find { |payload| !payload["name"] }
    params = URI.decode_www_form(URI(pageview.fetch("url")).query).to_h
    assert_equal "outreach", params["utm_source"]
    assert_equal "worship_handouts", params["utm_campaign"]
  end

  def capture_without_leaving_site
    inject_on_new_document(analytics_capture_source)
    visit root_path
    page.execute_script(<<~JS)
      document.addEventListener("click", (event) => {
        if (event.target.closest("a")?.origin !== location.origin) event.preventDefault()
      })
    JS
  end

  def follow_support_and_about_links
    click_link "Support PrintLyrics"
    click_link "About"
    assert_current_path about_path
    assert_selector "h1", text: "About PrintLyrics"
  end

  def follow_about_links
    click_link "Support PrintLyrics"
    click_link "Body Clock", exact: true
    click_link "find my email on Body Clock"
    click_link "Send me a note"
    assert_current_path feedback_path(reason: "idea")
  end

  def assert_about_events
    assert_equal 1, analytics_calls_named("pageview").count { |_, payload| URI(payload.fetch("url")).path == about_path }
    assert_equal [
      [ "Support Link Clicked", { "support_surface" => "entry" } ],
      [ "Support Link Clicked", { "support_surface" => "about" } ],
      [ "About Outbound Link Clicked", { "about_destination" => "body_clock" } ],
      [ "About Outbound Link Clicked", { "about_destination" => "body_clock_contact" } ]
    ], captured_umami_events.map { |name, payload| [ name, payload.fetch("data") ] }
  end
end

module SongbookSteps
  private

  def generate_two_sheets
    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"
    click_link "New sheet"
    fill_in "Lyrics", with: "Second song line"
    click_button "Preview lyric sheet"
  end

  def start_tracked_book
    visit root_path
    install_persistent_analytics_capture

    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"
    click_button "Start songbook"
    assert_text "Adding to a songbook with 1 song"
  end

  def combine_tracked_sheets
    visit root_path
    install_persistent_analytics_capture

    generate_two_sheets
    click_button "Make a songbook"
    assert_selector ".songbook-track", count: 2
  end
end

class SongbookOfferTest < OrganicConversionTestCase
  include SongbookSteps

  test "the toolbar gathers the offered sheets with the current layout in one step" do
    visit root_path
    install_persistent_analytics_capture

    generate_three_named_sheets

    find("[data-preview-value='l']").click
    click_button "Combine 3 sheets"

    assert_selector ".paper.size-l", count: 3
    assert_equal %w[First Second Third], all(".lyric-header h1").map(&:text)
    assert_equal 1, wait_for_umami_events("Songbook Created From Offer").size
  end

  test "a second sheet offers to gather the visit into one songbook" do
    visit root_path
    generate_named_pair

    assert_selector ".songbook-prompt", text: "2 sheets"
    click_button "Make a songbook"

    assert_current_path %r{/songbooks/}
    assert_selector ".songbook-track", count: 2
    assert_equal [ "First Song", "Second Song" ], all(".paper .lyric-header h1").map(&:text)
  end

  test "the blank entry form keeps a quiet way to combine sheets" do
    visit root_path
    refute_selector ".songbook-prompt"

    generate_two_sheets
    assert_selector ".songbook-prompt", text: "2 sheets"

    click_link "New sheet"

    assert_selector "#lyric_entry"
    assert_no_selector ".songbook-prompt"
    click_button "Combine 2 sheets into a songbook"

    assert_current_path %r{/songbooks/}
    assert_selector ".songbook-track", count: 2
  end

  test "declining the songbook suggestion keeps it away for the visit" do
    visit root_path
    generate_two_sheets
    assert_selector ".songbook-prompt", text: "2 sheets"

    click_button "Not now"
    refute_selector ".songbook-prompt"
    assert_button "Start songbook"

    assert_declined_on_later_pages
  end

  private

  def generate_three_named_sheets
    %w[First Second Third].each do |title|
      click_link "New sheet" unless title == "First"
      fill_in "Song title", with: title
      fill_in "Lyrics", with: "A line"
      click_button "Preview lyric sheet"
    end
  end

  def generate_named_pair
    fill_in "Song title", with: "First Song"
    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"
    refute_selector ".songbook-prompt"

    click_link "New sheet"
    fill_in "Song title", with: "Second Song"
    fill_in "Lyrics", with: "Second song line"
    click_button "Preview lyric sheet"
  end

  def assert_declined_on_later_pages
    click_link "New sheet"
    fill_in "Lyrics", with: "Third song line"
    click_button "Preview lyric sheet"

    assert_selector ".paper"
    refute_selector ".songbook-prompt"

    # The answer is the visit's, so the next page the server renders leaves the
    # offer out rather than asking again.
    click_link "New sheet"
    refute_selector ".songbook-prompt"
  end
end

class SongbookOfferAnalyticsTest < OrganicConversionTestCase
  include SongbookSteps

  test "the offer's own moments reach the tracker" do
    visit_tracked_home

    generate_two_sheets

    assert_selector ".songbook-prompt", text: "2 sheets"
    assert_includes captured_umami_events.map(&:first), "Songbook Offer Shown"

    click_button "Not now"
    refute_selector ".songbook-prompt"

    assert_includes captured_umami_events.map(&:first), "Songbook Offer Dismissed"
  end

  test "only the first offer counts through search, selection and later sheets" do
    generate_tracked_sheets

    assert_offer_reported
    revisit_offer

    with_lrc_lib_client(winter_client) { select_winter }

    assert_button "Combine 3 sheets"
    assert_no_selector ".songbook-prompt"
    assert_equal 1, umami_events_named("Songbook Offer Shown").size
  end

  private

  def generate_tracked_sheets
    visit_tracked_home
    2.times do |i|
      fill_in "Lyrics", with: "Song #{i}"
      click_button "Preview lyric sheet"
      click_link "New sheet" if i.zero?
    end
  end

  def assert_offer_reported
    assert_selector ".songbook-prompt", text: "2 sheets"
    showing = wait_for_umami_events("Songbook Offer Shown").sole.last
    assert_equal({ "songbook_offer_surface" => "sheet", "page_count_in_session" => "2" }, showing["data"])
  end

  def revisit_offer
    click_link "New sheet"
    assert_button "Combine 2 sheets into a songbook"
    page.go_back
    assert_button "Combine 2 sheets"
    assert_no_selector ".songbook-prompt"
    click_link "New sheet"
    # Wait for the live form before typing into a cached Turbo preview.
    assert_selector "html:not([data-turbo-preview]) #lyric_entry input[name=query]"
  end

  def winter_client
    result = LrcLibResult.from_api("id" => 42, "trackName" => "Winter",
      "artistName" => "Choir", "plainLyrics" => "Third line")
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [ result ] }
    client.define_singleton_method(:find) { |_| result }
    client
  end

  def select_winter
    fill_in "Song title or artist", with: "Winter"
    click_button "Search"
    assert_selector ".search-result"
    assert_no_selector ".songbook-prompt, #songbook-offer"
    click_button "Winter"
    assert_field "Lyrics", with: "Third line"
    assert_no_selector ".songbook-prompt, #songbook-offer"
    click_button "Preview lyric sheet"
  end
end

class SongbookCreationTest < OrganicConversionTestCase
  include SongbookSteps

  test "adding another song goes straight to the entry form" do
    start_named_book

    # One click, not two: the button used to stop at a set of one, so the
    # visitor had to find "Add a song" before doing what they just asked for.
    assert_text "Adding to a songbook with 1 song"
    assert_selector "form[action='#{lyrics_path}'] input[name='songbook']", visible: :all
    refute_selector ".songbook-tracks"

    fill_in "Song title", with: "Second Song"
    fill_in "Lyrics", with: "Second song line"
    click_button "Add to songbook"

    assert_selector ".songbook-track", count: 2
    assert_equal [ "First Song", "Second Song" ], all(".paper .lyric-header h1").map(&:text)
  end

  test "a set gathered from existing sheets records its creation once" do
    combine_tracked_sheets

    assert_offer_creation

    # Returning to the same set later is not another creation.
    set_path = current_path
    page.execute_script("Turbo.visit(#{set_path.to_json})")
    assert_selector ".songbook-track", count: 2
    assert_equal 1, created_songbook_calls.length
    assert_equal 1, analytics_calls_named("Songbook Created From Offer").length
  end

  test "restoring the set from the browser cache does not record the creation again" do
    combine_tracked_sheets
    assert_equal 1, created_songbook_calls.length

    within(".song-format-dock") { find("[data-preview-value='xl']").click }
    assert_selector ".paper.size-xl", count: 1

    leave_and_return

    assert_selector ".paper.size-xl .stanza", text: "First song line"
    assert_selector ".paper.size-m .stanza", text: "Second song line"
    assert_selector ".songbook-track", count: 2
    assert_equal 1, created_songbook_calls.length
    assert_equal 1, analytics_calls_named("Songbook Created From Offer").length
  end

  test "a set built by adding a song records its creation once" do
    start_tracked_book

    fill_in "Lyrics", with: "Second song line"
    click_button "Add to songbook"
    assert_selector ".songbook-track", count: 2

    assert_creation_by_adding_song

    click_link "Add a song"
    fill_in "Lyrics", with: "Third song line"
    click_button "Add to songbook"

    assert_selector ".songbook-track", count: 3
    assert_equal 1, created_songbook_calls.length
  end

  private

  def start_named_book
    visit root_path
    fill_in "Song title", with: "First Song"
    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"

    click_button "Start songbook"
  end

  def assert_offer_creation
    assert_equal 1, created_songbook_calls.length
    assert_equal "2", created_songbook_calls.first.dig(1, "props", "songbook_size")
    assert_equal "offer", created_songbook_calls.first.dig(1, "props", "songbook_origin")
    assert_equal 1, analytics_calls_named("Songbook Created From Offer").length
  end

  def leave_and_return
    # Leaving and returning with the Back button restores Turbo's cached copy of
    # this page, creation marker and all. The server's one-shot flag is long
    # consumed by then, so only the client can tell the two apart.
    click_link "Add a song"
    assert_selector "form[action='#{lyrics_path}']"
    page.go_back
  end

  def assert_creation_by_adding_song
    assert_equal 1, created_songbook_calls.length
    assert_equal "2", created_songbook_calls.first.dig(1, "props", "songbook_size")
    assert_equal "add_song", created_songbook_calls.first.dig(1, "props", "songbook_origin")
    # A set built by adding a song is the total only, never the offer subset.
    assert_empty analytics_calls_named("Songbook Created From Offer")
  end
end

class SongbookNavigationTest < OrganicConversionTestCase
  include SongbookSteps

  test "a one-song songbook is not reported as a creation" do
    visit root_path
    install_persistent_analytics_capture

    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"
    click_button "Start songbook"
    click_link "View songbook"

    assert_selector ".songbook-track", count: 1
    assert_empty created_songbook_calls
  end

  test "the songbook context notice clears the search below it" do
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First song line", title: "First Song"))

    visit root_path(songbook: songbook.token)

    gap_below = page.evaluate_script(<<~JS)
      (() => {
        const strip = document.querySelector(".songbook-context").getBoundingClientRect()
        const below = document.querySelector(".search-section").getBoundingClientRect()
        return Math.round(below.top - strip.bottom)
      })()
    JS

    assert_operator gap_below, :>=, 8
  end

  test "the songbook link leaves the entry frame" do
    songbook = Songbook.start_with(Lyric.create!(lyrics: "First song line", title: "First Song"))

    visit root_path(songbook: songbook.token)
    click_link "View songbook"

    assert_current_path songbook_path(songbook)
    assert_selector ".songbook-track", count: 1
    assert_no_text "Content missing"
  end

  test "a long song keeps its sheets together inside a set" do
    start_with_long_song
    fill_in "Song title", with: "Short Song"
    fill_in "Lyrics", with: "One short line"
    click_button "Add to songbook"

    assert_selector ".paper", minimum: 3
    # One heading per song: the set never runs two titles together, and a
    # continuation sheet carries only lyrics.
    assert_equal [ "Long Song", "Short Song" ], all(".paper .lyric-header h1").map(&:text)

    # Every printed page carries the mark, the bare continuation sheet
    # included, so a loose page from the middle of a set still says where it
    # came from.
    assert_selector "[data-preview-page] .sheet-mark", count: all("[data-preview-page]").count
  end

  test "songbook analytics redact both tokens" do
    start_tracked_book
    songbook_token = URI.decode_www_form(URI(current_url).query).to_h.fetch("songbook")
    fill_in "Lyrics", with: "Second song line"
    click_button "Add to songbook"

    assert_selector ".paper", count: 2
    refute_includes captured_analytics_calls.to_json, songbook_token

    assert_redacted_entry_urls

    assert_redacted_print_event(songbook_token)
  end

  private

  def start_with_long_song
    visit root_path
    fill_in "Song title", with: "Long Song"
    fill_in "Lyrics", with: long_lyrics
    click_button "Preview lyric sheet"
    click_button "Start songbook"
    assert_text "Adding to a songbook with 1 song"
  end

  def assert_redacted_entry_urls
    entry_urls = captured_analytics_calls.filter_map { |call| call.dig(1, "url") }
      .select { |url| URI(url).query.to_s.include?("songbook") }
    refute_empty entry_urls
    assert(entry_urls.all? { |url| URI.decode_www_form(URI(url).query).to_h["songbook"] == ":token" })
  end

  def assert_redacted_print_event(songbook_token)
    reset_analytics_capture
    stub_native_print
    click_button "Print all"

    entries = analytics_order
    print_call = entries.find { |entry| entry["name"] == "Print Dialog Opened" }
    assert_equal "/songbooks/:token", URI(print_call.fetch("url")).path
    refute_includes entries.to_json, songbook_token
    refute_includes entries.to_json, Lyric.last.token
  end
end

class PrintControlsTest < OrganicConversionTestCase
  include SongbookSteps

  PAPER_AND_COUNT_VISIBLE = <<~JS.freeze
    [...document.querySelectorAll(".paper, .page-summary")].every(element => {
      const rect = element.getBoundingClientRect()
      const bar = document.querySelector(".control-bar").getBoundingClientRect()
      return rect.top >= bar.bottom && rect.left >= 0 && rect.right <= Math.min(bar.right, window.innerWidth)
    })
  JS

  CONTROLS_REACHABLE = <<~JS.freeze
    [...document.querySelectorAll(".control-bar button, .control-bar a")].every(element => {
      const rect = element.getBoundingClientRect()
      if (rect.left < 0 || rect.right > window.innerWidth) return false
      return [rect.left + 2, rect.right - 2].every(x =>
        element.contains(document.elementFromPoint(x, rect.top + rect.height / 2))
      )
    })
  JS

  BLOCK_STORAGE_AND_STUB_PRINT = <<~JS.freeze
    for (const name of ["localStorage", "sessionStorage"]) {
      Object.defineProperty(window, name, {
        configurable: true,
        get() { throw new DOMException("storage blocked", "SecurityError") }
      })
    }
    for (const method of ["getItem", "setItem", "removeItem"]) {
      Object.defineProperty(Storage.prototype, method, {
        configurable: true,
        value() { throw new DOMException("storage blocked", "SecurityError") }
      })
    }
    window.__printed = false
    window.print = () => { window.__printed = true }
  JS

  test "previews keep the print controls and the entire sheet in view" do
    lyric = Lyric.create!(title: "First Song", lyrics: "First line")
    songbook = Songbook.start_with(lyric)

    [ lyric_path(lyric), songbook_path(songbook) ].each do |path|
      [ 320, 390, 701, 768, 1280 ].each do |width|
        assert_controls_fit(path, width)
      end
    end
  end

  test "combining sheets leaves the phone print action reachable" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 320, height: 640, mobile: true, deviceScaleFactor: 1)
    visit root_path
    generate_two_sheets

    assert_button "Combine 2 sheets"
    assert page.evaluate_script(CONTROLS_REACHABLE)
    assert page.evaluate_script(<<~JS)
      document.querySelector(".songbook-prompt").getBoundingClientRect().top >=
        document.querySelector(".control-bar").getBoundingClientRect().bottom
    JS
  end

  test "printing and pagination survive blocked browser storage" do
    # A browser that blocks storage throws on the property itself and on every
    # method call, which used to take the preview and the print dialog with it.
    inject_on_new_document(BLOCK_STORAGE_AND_STUB_PRINT)

    visit root_path
    fill_in "Lyrics", with: "First line"
    click_button "Preview lyric sheet"

    assert_text "First line"
    assert_selector "[data-preview-page]", count: 1
    assert_selector ".page-summary", text: /1 page/

    within(".control-bar") { click_button "Print" }
    assert page.evaluate_script("window.__printed")
  end

  private

  def assert_wide_text_fits(path)
    bar = find(".control-bar")
    bar.execute_script("this.style.letterSpacing = '0.12em'")
    assert bar.evaluate_script("this.scrollWidth <= this.clientWidth"), "Toolbar overflow with wider text on #{path}"
  end

  def assert_controls_fit(path, width)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: width, height: 844, mobile: false, deviceScaleFactor: 1)
    visit path
    assert_selector ".page-summary", text: /1 page/
    # The fixed bar excludes the reserved scrollbar gutter even when innerWidth includes it.
    assert page.evaluate_script(PAPER_AND_COUNT_VISIBLE), "Clipped paper or page count at #{width}px on #{path}"
    assert page.evaluate_script(CONTROLS_REACHABLE), "Clipped or covered control at #{width}px on #{path}"

    # Wider system fonts can push Print past the edge just above the phone breakpoint.
    assert_wide_text_fits(path) if width == 701
  end
end

class SongbookPrintTest < OrganicConversionTestCase
  test "a songbook prints every song in one job and reports the set" do
    start_first_song
    add_second_song
    assert_two_printed_pages
    assert_generation_events

    reset_analytics_capture
    stub_native_print
    click_button "Print all"

    entries = analytics_order
    native_print_index = assert_print_dialog_event(entries)

    assert_songbook_print_event(entries, native_print_index)
  end

  private

  def start_first_song
    visit root_path
    install_persistent_analytics_capture

    fill_in "Song title", with: "First Song"
    fill_in "Lyrics", with: "First song line"
    click_button "Preview lyric sheet"
    assert_text "First song line"

    click_button "Start songbook"
    assert_text "Adding to a songbook with 1 song"
  end

  def add_second_song
    fill_in "Song title", with: "Second Song"
    fill_in "Lyrics", with: "Second song line"
    click_button "Add to songbook"

    assert_selector ".paper", count: 2
    assert_equal [ "First Song", "Second Song" ], all(".paper .lyric-header h1").map(&:text)
  end

  def assert_two_printed_pages
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    begin
      assert_equal 2, printed_page_geometry.length
    ensure
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "screen")
    end
  end

  def assert_generation_events
    # The generation funnel keeps reporting its buckets from the new surface.
    generated = captured_analytics_calls.select { |call| call[0] == "Print Page Generated" }
    assert_equal [ "1", "2" ], generated.map { |call| call.dig(1, "props", "page_count_in_session") }
    assert_equal 1, captured_analytics_calls.count { |call| call[0] == "Second Print Page Generated" }
  end

  def assert_print_dialog_event(entries)
    print_event_index = entries.index { |entry| entry["name"] == "Print Dialog Opened" }
    native_print_index = entries.index { |entry| entry["name"] == "print" }
    assert print_event_index
    assert native_print_index
    assert_operator print_event_index, :<, native_print_index
    assert_equal "songbook", entries.dig(print_event_index, "data", "entry_method")
    assert_equal "2", entries.dig(print_event_index, "data", "songbook_size")
    native_print_index
  end

  def assert_songbook_print_event(entries, native_print_index)
    # Printing a set is also its own event, so the set prints stay countable
    # while the dialog total stays continuous.
    set_print_index = entries.index { |entry| entry["name"] == "Songbook Printed" }
    assert set_print_index
    assert_operator set_print_index, :<, native_print_index
    assert_equal 1, entries.count { |entry| entry["name"] == "Songbook Printed" }
  end
end

class UmamiPayloadTest < OrganicConversionTestCase
  include SongbookSteps

  test "umami reports each event under its own name and redacts saved pages" do
    generate_tracked_page

    lyric = Lyric.last
    assert_redacted_page_events

    assert_redacted_prompt

    assert_private_lyrics(lyric)

    page.execute_script("window.print = () => {}")
    within(".control-bar") { click_button "Print" }

    assert_event_names
  end

  test "umami reports the songbook events with their properties" do
    combine_tracked_sheets

    created = captured_umami_events.find { |name, _| name == "Songbook Created" }
    assert created
    assert_equal "2", created.last.dig("data", "songbook_size")
    assert_equal "offer", created.last.dig("data", "songbook_origin")
    assert_equal 1, captured_umami_events.count { |name, _| name == "Songbook Created From Offer" }
  end

  test "umami redacts a saved page that referred the visit" do
    lyric = Lyric.create!(lyrics: "Shared line", title: "Shared Song")

    visit lyric_path(lyric)
    assert_text "Shared line"
    install_persistent_analytics_capture

    add_home_link
    click_link "Home"
    assert_selector "h1", text: "Make a lyric sheet"

    assert_redacted_referrer(lyric)
  end

  test "a saved page reached with a trailing slash still redacts its token" do
    lyric = Lyric.create!(lyrics: "Shared line", title: "Shared Song")

    # Rails serves `/lyrics/<token>/` as the same page, so a shared link that
    # gained a slash would otherwise report the real token to every destination.
    visit root_path
    install_persistent_analytics_capture
    visit "#{lyric_path(lyric)}/"
    assert_text "Shared line"

    pageview = captured_umami_payloads.last
    assert_equal "/lyrics/:token", URI(pageview.fetch("url")).path
    assert_equal "/lyrics/:token", pageview.fetch("title")
    refute_includes captured_umami_payloads.to_json, lyric.token
    refute_includes captured_analytics_calls.to_json, lyric.token
  end

  private

  def generate_tracked_page
    visit_tracked_home

    fill_in "Song title", with: "Test Song"
    fill_in "Artist", with: "Test Artist"
    fill_in "Lyrics", with: "Line one"
    click_button "Preview lyric sheet"
    assert_selector "body[data-generated-page-key]"
    assert_text "Test Song"
  end

  def assert_redacted_page_events
    pageview = captured_umami_payloads.find { |payload| !payload["name"] }
    generated = captured_umami_events.find { |name, _| name == "Print Page Generated" }
    assert pageview
    assert generated
    assert_redacted_locations(pageview, generated.last)
  end

  def assert_redacted_locations(pageview, generated)
    # Umami fills the location, title, and referrer from the document unless the
    # payload replaces them, and on a saved page the document carries all three.
    assert_equal "/lyrics/:token", URI(pageview.fetch("url")).path
    assert_equal "/lyrics/:token", pageview.fetch("title")
    assert_equal "/lyrics/:token", URI(generated.fetch("url")).path
    assert_equal "1", generated.dig("data", "page_count_in_session")
  end

  def assert_redacted_prompt
    # The sheet's own feedback prompt rides in the response that generated the
    # sheet, so the load that follows it reports the showing — and reports the
    # sheet in the redacted form, never as the page the visitor is on.
    prompt = captured_umami_events.find { |name, _| name == "Feedback Prompt Shown" }
    assert_equal "/lyrics/:token", URI(prompt.last.fetch("url")).path
  end

  def assert_private_lyrics(lyric)
    refute_includes captured_umami_payloads.to_json, lyric.token
    refute_includes captured_umami_payloads.to_json, lyric.title
    refute_includes captured_umami_payloads.to_json, lyric.artist
  end

  def assert_event_names
    # Umami keeps the product's names verbatim, spaces and all, so there is no
    # mapping table between the two, and a pageview is the payload with no name.
    assert_equal(
      [ "Manual Entry Submitted", nil, "Print Page Generated", "Account Prompt Shown", "Feedback Prompt Shown", "Print Dialog Opened" ],
      captured_umami_payloads.map { |payload| payload["name"] }
    )
  end

  def add_home_link
    # A same-origin referrer is itself a saved page, and the tracker reports
    # document.referrer on every payload unless the payload replaces it. The
    # link leaves Turbo so the browser records a real referrer.
    page.execute_script(<<~JS)
      const link = document.createElement("a")
      link.href = #{root_path.to_json}
      link.dataset.turbo = "false"
      link.textContent = "Home"
      document.body.append(link)
    JS
  end

  def assert_redacted_referrer(lyric)
    pageview = captured_umami_payloads.find { |payload| !payload["name"] }
    assert pageview
    assert_equal "/lyrics/:token", URI(pageview.fetch("referrer")).path
    refute_includes captured_umami_payloads.to_json, lyric.token
  end
end

class SearchRetryTest < OrganicConversionTestCase
  test "editing a miss keeps the original search and a title retry submits once in the frame" do
    with_lrc_lib_client(retry_client) do
      search_without_matches
      edit_original_search

      search_with_missing_artist
      click_button "Search title only"
      assert_selector ".search-result", text: "Another Band"
      assert_field "query", with: "Lost Tune"
      assert_retry_events
    end
  end

  private

  def retry_client
    result = LrcLibResult.from_api("id" => 1, "trackName" => "Lost Tune", "artistName" => "Another Band")
    client = Object.new
    client.define_singleton_method(:search_by_fields) { |**| [] }
    client.define_singleton_method(:search) { |q, **| q == "lost tune" ? [ result ] : [] }
    client
  end

  def search_without_matches
    visit root_path
    page.execute_script(analytics_capture_source)
    fill_in "Song title or artist", with: "Stand by Me"
    click_button "Search"
    assert_text "No matches found"
    assert_no_button "Search title only"
  end

  def edit_original_search
    click_link "Try another search"
    assert_selector "#query:focus"
    assert_field "query", with: "Stand by Me"
    assert_no_selector ".search-miss"
    assert_equal 1, analytics_calls_named("Song Search Submitted").size
  end

  def search_with_missing_artist
    fill_in "query", with: "Lost Tune by Missing Singer"
    click_button "Search"
    assert_button "Search title only"
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.querySelector('.search-miss').scrollWidth <= document.querySelector('.search-miss').clientWidth")
  end

  def assert_retry_events
    assert_equal 3, analytics_calls_named("Song Search Submitted").size
    assert_equal 2, analytics_calls_named("Song Search Missed").size
    assert_not_includes captured_umami_payloads.to_json, "Lost Tune"
    assert_equal 2, SearchMiss.count
  end
end

class SongChoiceTest < OrganicConversionTestCase
  PHONE = { width: 390, height: 664, deviceScaleFactor: 1, mobile: true }.freeze

  test "a phone lands on the loaded lyrics and can go back to the other matches" do
    results = [ "First Album", "Second Album" ].each.with_index(1).map { |album, id| recording(id, "Winter Road", album: album) }

    with_lrc_lib_client(client_for("winter road" => results)) do
      find_both_albums

      select_first_album

      reopen_matches
      assert_equal [ "Song Search Submitted", "Song Result Selected", "Song Matches Reopened" ],
        captured_umami_events.map(&:first)
    end
  end

  test "a close match keeps the miss on record and loads like any other song" do
    song = recording(1, "Winter Road")

    with_lrc_lib_client(client_for("winter road" => [ song ])) do
      find_close_match

      click_button "Winter Road"
      assert_field "Lyrics", with: /Snow/
      click_button "See other matches"
      assert_text "No exact match. Is it one of these?"

      assert_equal 1, SearchMiss.count
      assert_equal 1, analytics_calls_named("Song Search Missed").size
    end
  end

  private

  def open_on_a_phone
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", **PHONE)
    visit root_path
    page.execute_script(analytics_capture_source)
  end

  def recording(id, title, album: "Album")
    LrcLibResult.from_api("id" => id, "trackName" => title, "artistName" => "Test Artist", "albumName" => album,
      "duration" => 180, "plainLyrics" => ([ "Snow on the road\nLine two\nLine three" ] * 8).join("\n\n"))
  end

  def client_for(answers)
    Object.new.tap do |client|
      client.define_singleton_method(:search) { |query, **| answers.fetch(query, []) }
      client.define_singleton_method(:find) { |id| answers.values.flatten.find { |row| row.id == id.to_i } }
    end
  end

  def assert_in_viewport(selector)
    box = page.evaluate_script("(({ top, bottom }) => [top, bottom, innerHeight])(document.querySelector('#{selector}').getBoundingClientRect())")
    assert box[0] >= 0 && box[1] <= box[2], "#{selector} is outside the screen: #{box}"
  end

  def find_both_albums
    open_on_a_phone
    fill_in "query", with: "Winter Road"
    click_button "Search"
    assert_text "First Album"
    assert_text "Second Album"
  end

  def select_first_album
    first(".search-result-button").click
    assert_selector "#lyric_review:focus", text: "Lyrics loaded"
    assert_in_viewport "#lyric_review"
    assert_in_viewport ".lyrics-form .button-primary"
  end

  def reopen_matches
    click_button "See other matches"
    assert_selector ".search-result", count: 2
    assert_selector "#song-search-results:focus"
    assert_in_viewport "#query"
  end

  def find_close_match
    open_on_a_phone
    fill_in "query", with: "Winter Road Quixby Plomar"
    click_button "Search"
    assert_text "No exact match. Is it one of these?"
    assert_link "Paste lyrics"
    wait_for_analytics_event("Song Search Missed")
  end
end

class EntrySubmissionTest < OrganicConversionTestCase
  test "a search that finds nothing reports its attempt and its miss once" do
    client = Object.new
    client.define_singleton_method(:search) { |_, **| [] }

    with_lrc_lib_client(client) do
      submit_unsuccessful_search
      assert_single_attempt

      restore_cached_miss
      assert_single_private_miss

      switch_to_manual_entry
      submit_manual_entry
    end
  end

  test "the manual form reports its attempt before the page it generates" do
    visit_tracked_home

    fill_in "Song title", with: "Practice Song"
    fill_in "Lyrics", with: "A line we typed ourselves"
    click_button "Preview lyric sheet"
    assert_selector "body[data-generated-page-key]"

    calls = captured_analytics_calls
    assert_attempt_before_generation(calls)
    # The event names the moment; what the visitor typed stays out of it.
    refute_includes calls.to_json, "A line we typed ourselves"
    refute_includes calls.to_json, "Practice Song"
  end

  private

  def submit_unsuccessful_search
    visit root_path
    install_persistent_analytics_capture
    # The results arrive in a Turbo frame, which is this same document, so the
    # capture has to be live here as well as in the document that follows.
    page.execute_script(analytics_capture_source)

    fill_in "Song title or artist", with: "A song nobody has"
    click_button "Search"
    assert_text "No matches found"
    wait_for_analytics_event("Song Search Missed")
  end

  def restore_cached_miss
    # The miss rides the response that carried it, so returning to a panel
    # restored from Turbo's cache is not another miss.
    page.execute_script("Turbo.visit('/print-lyrics-on-one-page')")
    assert_current_path "/print-lyrics-on-one-page"
    page.go_back
    assert_selector ".search-miss"
  end

  def assert_single_attempt
    assert_equal 1, analytics_calls_named("Song Search Submitted").length
    assert_equal 1, analytics_calls_named("Song Search Missed").length
  end

  def assert_single_private_miss
    assert_single_attempt
    assert_equal "A song nobody has", SearchMiss.sole.query
    assert_not_includes captured_umami_payloads.to_json.downcase, "a song nobody has"
  end

  def switch_to_manual_entry
    click_link "Paste lyrics"
    assert_no_selector ".search-miss"
    assert_selector "#lyric_lyrics:focus"
    assert_field "Song title", with: "A song nobody has"
  end

  def submit_manual_entry
    # The manual form reports its own attempt, which is the other way in.
    fill_in "Lyrics", with: "A line we typed ourselves"
    click_button "Preview lyric sheet"
    assert_selector "body[data-generated-page-key]"

    assert_equal 1, analytics_calls_named("Manual Entry Submitted").length
    assert_equal 1, analytics_calls_named("Song Search Missed").length
  end

  def assert_attempt_before_generation(calls)
    attempt = calls.index { |call| call[0] == "Manual Entry Submitted" }
    generated = calls.index { |call| call[0] == "Print Page Generated" }
    assert attempt
    assert generated
    assert_operator attempt, :<, generated
    assert_equal 1, analytics_calls_named("Manual Entry Submitted").length
  end
end

class SongbookUpgradeBrowserTest < OrganicConversionTestCase
  test "the paid offer stays off paper and an unavailable checkout keeps the free book usable" do
    previous = SongbookCheckoutsController.checkout_factory
    SongbookCheckoutsController.checkout_factory = -> { raise SongbookCheckout::Unavailable }
    with_songbook_checkout do
      book = open_full_book
      assert_offer_stays_off_paper
      try_unavailable_checkout
      assert_private_checkout_events(book)
    end
  ensure
    SongbookCheckoutsController.checkout_factory = previous
  end

  private

  def open_full_book
    book = Songbook.start_with(*10.times.map { |i| Lyric.create!(title: "Caroling #{i}", lyrics: "Our winter song") })
    inject_on_new_document(analytics_capture_source)
    visit songbook_path(book)
    wait_for_umami_events("Songbook Upgrade Shown")
    assert_text "10 of 10 free songs"
    assert_button "Upgrade for $6.99"
    book
  end

  def assert_offer_stays_off_paper
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "print")
    assert_no_selector "#songbook-capacity"
    assert_selector ".paper", count: 10
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", media: "screen")
  end

  def try_unavailable_checkout
    click_button "Upgrade for $6.99"
    assert_text "Checkout is unavailable"
    assert_button "Print all"
    assert_selector ".paper", count: 10
  end

  def assert_private_checkout_events(book)
    assert_equal 1, umami_events_named("Songbook Upgrade Shown").size
    assert_equal 1, umami_events_named("Songbook Checkout Requested").size
    payloads = captured_umami_payloads.to_json
    assert_not_includes payloads, book.token
    assert_not_includes payloads, "Caroling"
    assert_not_includes payloads, "checkout.stripe.com"
  end
end
