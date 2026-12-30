# Measurement contract

Use self-hosted Umami to see where visitors stop between an attempt, an output
and a completion. For PrintLyrics, those steps are searching or submitting the
form, generating a sheet and starting a print. Use private search records and
voluntary feedback to investigate why a step failed.

## Search data and feedback

**Rails saves missed searches automatically.** The browser reports the miss
to Umami without the search terms. Umami receives the song a visitor typed
only if they submit it as feedback.

| Record | When it happens | What it contains |
| --- | --- | --- |
| Private `search_misses` row | A valid search finishes with zero matches, even on a cache hit or with analytics blocked | Search wording, timestamp, attempts, printable candidate counts and rejection counts by reason, elapsed time, deadline status, songbook context and the visit's sheet count |
| Umami `Song Search Missed` | The browser loads the empty results frame | Event name with no custom properties. The query and attempts stay out of this event. |
| Saved feedback and Umami `Feedback Submitted` | The visitor submits feedback, verification succeeds and Rails saves it | The server reports the surface, optional song query, note and selected reason to Umami. The reply email and exact sheet count stay in the feedback table. |

### Private search records

Count one miss per submission, including repeats. A fallback that finds a match,
invalid input, an outage or a failed selection produces no miss. If writing the
record fails, log the error class and keep manual entry available.

A miss can offer up to three close matches: verified songs the spelling
suggests, then records whose title the visitor typed in full while something
else in the query didn't fit. The search still counts as a miss. **See other matches** repeats a search the visitor has already
seen, so it reports `Song Matches Reopened` and records neither a search nor a miss.

**Try another search** focuses the existing field without reporting an event.
**Search title only** submits a new search and reports one `Song Search Submitted`.
Rejection counts stay in the private attempt data. Never include candidate
metadata or lyrics in diagnostics.

[SearchMiss](../app/models/search_miss.rb) redacts common links and email
addresses and drops the attempted search terms when it redacts a query. The
record has no account, session, IP address or saved-page identifier. Treat the
remaining text as private. Share aggregate counts only.

- `bin/kamal search-misses` ranks repeated queries and summarizes outcomes.
- `bin/kamal search-miss-list` shows individual searches and attempts.
- `bin/kamal purge` removes records at least 180 days old. Cleanup is explicit.

See [Reviewing search misses](../README.md#reviewing-search-misses) for the
report fields and local commands. Use Umami for both sides of a funnel rate.
A browser can block analytics while Rails still records the miss.

### Where search terms go

Rails sends search variants to LRCLIB when it needs results from the source.
**Search the web** opens a search engine with the query only when the visitor
clicks it. Keep that link untracked because its URL contains the query.

[UmamiClient](../app/services/umami_client.rb) sends `Feedback Submitted`,
the sole server-side analytics event and the only one allowed to carry text
from the visitor. It uses the submitted feedback fields, never a lookup in
`search_misses`. It forwards the visitor's IP address and User-Agent to the
site's own Umami instance for session attribution. A reporting failure leaves
the saved feedback intact.

The `feedback_surface` values map to fixed paths. `search_miss` uses `/`,
`sheet` uses `/lyrics/:token` and `feedback_page` uses `/feedback`.
`feedback_reason` must come from [Feedback::REASONS](../app/models/feedback.rb).
Omit blank fields. Read submitted text in Umami's **Event data**.

## Browser privacy rules

Keep `data-auto-track="false"` on the tracker. Route every browser pageview
and event through [analytics.js](../app/javascript/lib/analytics.js).

- Exclude search text, lyrics, song titles, artists, albums, source IDs, share
  tokens, account identifiers and email addresses from browser payloads.
  Use fixed labels for tracked links and omit their destination URLs.
- Use `analyticsUrl`, `analyticsTitle` and `analyticsReferrer` on every send.
  Saved paths and titles become `/lyrics/:token`, `/songbooks/:token` or
  `/setlists/:token`. The blank form at `/setlists/new` keeps its path. This covers
  nested paths, format suffixes and trailing slashes. Reduce local
  checkout return URLs to `/checkout`. Drop saved-page and checkout query
  strings, mask the `songbook` parameter elsewhere and strip fragments.
  Apply the same URL rules to same-origin referrers. Omit Stripe Checkout
  referrers and preserve other external referrers for attribution.
- Keep Stripe URLs, checkout references, payment IDs and buyer details out
  of analytics.
- Let Umami read campaign parameters from the landing URL. The
  [printed QR code](../app/helpers/application_helper.rb) opens the homepage
  with `utm_source=paper` and no share token. A landing pageview measures a
  visit from paper. There is no scan event.

## Event reference

Use these names verbatim in code and dashboards. The last column lists all
custom properties for each event. A dash means none. Pageviews have no event
name or custom properties.

| Event | What counts | Custom properties |
| --- | --- | --- |
| `Song Search Submitted` | Search form submitted | — |
| `Song Search Missed` | Empty results frame loaded | — |
| `Song Result Selected` | Result or close match selected, or its lookup retried | — |
| `Song Matches Reopened` | **See other matches** submitted after lyrics loaded | — |
| `Manual Entry Submitted` | Generate form submitted, including after selecting a result | — |
| `Print Page Generated` | A newly generated sheet loaded, alone or in a songbook | `page_count_in_session` |
| `Second Print Page Generated` | The visit generated its second distinct sheet | — |
| `Print Dialog Opened` | A print attempt from the control or browser | `entry_method` (`print_page` or `songbook`), `page_count_in_session`, `songbook_size` for songbooks |
| `Songbook Offer Shown` | The first eligible standalone sheet displayed the invitation, once per PrintLyrics visit | `songbook_offer_surface` (`sheet`), `page_count_in_session` |
| `Songbook Offer Dismissed` | The visitor submitted **Not now** | — |
| `Setlist Link Clicked` | A visitor followed the homepage link to the setlist form | — |
| `Setlist Submitted` | The visitor submitted a pasted list, including one that was rejected | — |
| `Setlist Matched` | Every line was looked up, once per list per tab | `setlist_size` (`2-10`, `11-25`, `26-50`, `51-100`), `setlist_found` (`all`, `most` for 75% or more, `some`, `none`) |
| `Setlist Lookup Paused` | Lookups failed and the retry appeared, once per list per tab | `setlist_size`, `setlist_found` so far |
| `Setlist Song Fixed` | The visitor submitted a change to one line, including repeats | `setlist_fix` (`choose`, `search`, `paste`, `leave_out`, `put_back`) |
| `Songbook Created` | A songbook reached at least two songs | `songbook_origin` (`offer`, `add_song` or `setlist`), `songbook_size` |
| `Songbook Created From Offer` | The offer produced that songbook | — |
| `Songbook Printed` | A print attempt from a songbook preview | `songbook_size` |
| `Songbook Upgrade Shown` | An eligible book displayed the price, once per book per tab when session storage works | `upgrade_source` (`setlist` when pasted songs are waiting, otherwise `book`), `page_count_in_session` |
| `Songbook Checkout Requested` | The visitor submitted the checkout form, including repeat attempts | `upgrade_source` |
| `Songbook Upgraded` | The buyer's browser returned from Stripe and the payment was confirmed, once per purchase. Buyers who close the tab are not counted | `upgrade_source`, `page_count_in_session` |
| `Feedback Prompt Shown` | The generated sheet displayed its feedback prompt | `page_count_in_session` |
| `Feedback Submitted` | Verified feedback saved and reported by Rails | `feedback_surface`, `song_query`, `feedback_note`, `feedback_reason` |
| `Account Prompt Shown` | A fresh response displayed the save prompt | `account_prompt_surface` (`sheet` or `songbook`), `page_count_in_session` |
| `Account Prompt Dismissed` | Rails recorded the dismissal | `account_prompt_surface` when valid, `page_count_in_session` |
| `Account Created` | Registration succeeded | `account_method` (`password` or `google`), `page_count_in_session` |
| `Account Signed In` | An existing account signed in | `account_method`, `page_count_in_session` |
| `Library Item Saved` | A new item entered the library | `saved_item_type` (`lyric` or `songbook`), `save_source` (`library` or `account_prompt`), `page_count_in_session` |
| `Account Library Opened` | A signed-in visitor loaded the library | `page_count_in_session` |
| `Support Link Clicked` | A visitor followed a tip link | `support_surface` (`entry` or `about`) |
| `About Outbound Link Clicked` | A visitor followed a Body Clock link | `about_destination` (`body_clock` or `body_clock_contact`) |

`page_count_in_session` and `songbook_size` use `1`, `2`, `3-5` and `6+`.
The first bucket includes zero. [Visit](../app/models/visit.rb) counts distinct
sheets across tabs in a browser session with a 30-minute inactivity window.
The page count reflects the running total when the server rendered the page.

## Saved funnels

Read these in Umami or with `run_funnel`. Use the same window and population
when comparing steps. Sitewide visitor and pageview totals include traffic
that never used the tool.

| Funnel | Window | Steps |
| --- | --- | --- |
| Search to printer | 60 min | `Song Search Submitted` → `Song Result Selected` → `Print Page Generated` → `Print Dialog Opened` |
| Search to miss | 60 min | `Song Search Submitted` → `Song Search Missed` |
| Sheet to printer | 60 min | `Print Page Generated` → `Print Dialog Opened` for a single sheet |
| Set to printer | 24 h | `Songbook Created` → `Songbook Printed` |
| Offer to printed set | 24 h | `Songbook Offer Shown` → `Songbook Created From Offer` → `Songbook Printed` |
| Setlist to upgrade | 24 h | `Setlist Submitted` → `Setlist Matched` → `Songbook Created` → `Songbook Upgrade Shown` → `Songbook Checkout Requested` → `Songbook Upgraded`, with `upgrade_source` `setlist` where it applies |
| Account to saved item | 24 h | `Account Prompt Shown` → `Account Created` → `Library Item Saved` |

### Reading the counts

- **Search.** Selection precedes lyric loading. Retries, invalid submissions
  and outages make subtraction unreliable as a measure of abandonment.
  Compare `Feedback Submitted` on `search_miss` with `Song Search Missed`
  to estimate responses to the miss prompt. The server can report feedback
  even when a browser blocks the miss event.
- **Close matches.** Read `Song Result Selected` as the next step after
  `Song Search Missed`, using individual sessions. Before close matches this
  happened after 1 of 709 misses, so nearly every such selection is one.
- **Wrong picks.** Compare `Song Matches Reopened` with `Song Result Selected`
  for the share of loaded songs that weren't the one the visitor wanted.
- **Generation.** The generate form also handles selected songs. Compare
  `Manual Entry Submitted` and `Print Page Generated` as a generation check.
  Neither count isolates visitors who pasted lyrics.
- **Songbooks.** Read `Second Print Page Generated` separately from the
  ordered funnels. A visit can complete an older draft with just one new sheet.
  Divide `Songbook Created From Offer` by `Songbook Created` for the share of
  creations from the offer. For offer conversion, use the percentage of visits
  that reach step two of **Offer to printed set** within 24 hours of step one.
  **Make a songbook** and the later **Combine** actions all count toward
  `Songbook Created From Offer`. Only the full invitation reports a showing.
  Compare the share of exposed visits that start printing a set as well.
  Older releases counted every render, including entry and search responses.
  Use distinct exposed visits when comparing across the change.
- **Upgrades.** Compare `Songbook Upgrade Shown` with `Songbook Checkout Requested`
  over 24 hours. Submissions include canceled and interrupted checkouts.
  Count [confirmed orders](organic-search-operations.md#measure-songbook-upgrades)
  in the application database and reconcile them with Stripe.
- **Setlists.** Compare `Setlist Submitted` with `Songbook Created` where
  `songbook_origin` is `setlist`, then split the upgrade events by
  `upgrade_source`. Songs added from a list do not report
  `Print Page Generated`. `bin/rails setlists:report` has the counts the browser
  cannot see: songs found, songs missed and paid books.
- **Completions.** A print attempt cannot confirm a physical print. Only the
  payment provider can confirm a tip. At low volumes, investigate large losses
  before drawing conclusions from small changes.

## Reporting and deduplication

[application.js](../app/javascript/application.js) connects the view markers
to the browser dispatcher. Keep the event name beside the relevant control
or response.

| Trigger | Reporting rule |
| --- | --- |
| Form submit | Capture `data-analytics-submit` and fixed `data-analytics-props` before Turbo intercepts the form. |
| Link click | Read `data-analytics-click` and fixed `data-analytics-props` on primary and middle clicks. Leave navigation uninterrupted. |
| `turbo:frame-load` | Read `data-analytics-response` for the miss and process page-response markers in the frame. Back navigation restores the panel without another frame load. |
| `turbo:load` | Send one pageview, check the body markers for new sheets and songbooks, then process page-response markers. |
| Print | The [preview controller](../app/javascript/controllers/preview_controller.js) handles the print control and `beforeprint`. Ignore another report within three seconds, because Safari can raise `beforeprint` again for the same dialog. |

Pair `data-analytics-page-response` with `data-analytics-response-key`.
Use `data-analytics-props` for fixed labels. The visit records the first
songbook invitation separately from its answer, across tabs. The invitation
is removed from Turbo snapshots. Rails passes completed account actions through
one-shot session markers after redirect. [Per-tab storage](../app/javascript/lib/reported_events.js)
prevents Turbo snapshots from reporting the same response, sheet or songbook
again. Keep deduplication keys out of analytics.

## Changing the contract

1. Define an attempt, output and completion for each new tool. Name events
   `<Product Noun> <Past-Tense Verb>` and funnels `<entry> to <outcome>`.
   Document the question each event answers. Keep a subset as its own event
   when it needs a separate count or funnel step.
2. Update the event table and reporting code together. Verify payloads with
   the [production smoke test](organic-search-operations.md#production-event-smoke-test)
   and check **Events** and **Event data**. Save the relevant funnels.
3. Keep product limits in application state. Analytics failures must never
   block an action. Keep account identity out of analytics and follow the
   [product guidance](../PRODUCT.md) and [indexing rules](organic-search-operations.md)
   for new surfaces.
4. Remove retired markers and their entries together. Audit the dashboard
   quarterly for unexpected names. Review listed events with no activity
   for 30 days before deciding whether to retire them.
