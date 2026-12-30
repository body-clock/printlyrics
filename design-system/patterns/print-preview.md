---
sourcesHash: b3d3478c41b344ed4719c876369b9e80a04786f1dd9034f54df5d9375f251a46
id: print-preview
description: >-
  Review a lyric sheet or songbook, adjust size and columns, and print or save
  as PDF. Upgraded books include a table of contents and numbered pages.
status: discoverable
sources:
  - app/views/lyrics/_combine_sheets.html.erb
  - app/views/lyrics/show.html.erb
  - app/views/songbooks/show.html.erb
  - app/views/songbooks/_capacity.html.erb
  - app/views/songbooks/_tracks.html.erb
  - app/javascript/controllers/songbook_list_controller.js
  - app/javascript/lib/songbook_update.js
  - app/views/shared/_preview_controls.html.erb
  - app/javascript/controllers/preview_controller.js
  - app/javascript/lib/songbook_contents.js
  - app/javascript/controllers/layout_preference_controller.js
tests:
  - test/system/best_fit_test.rb
  - test/system/organic_conversion_test.rb
  - test/system/songbook_layout_test.rb
  - test/system/songbook_editing_test.rb
  - test/system/songbook_contents_test.rb
---

# Print preview

## When to use

- A generated lyric page or an existing songbook.
- The visitor needs to compare the screen preview with what will print and
  adjust the two supported display dimensions.

## When not to use

- The entry form or editing. Use the lyric-entry pattern.
- A print-only job with no screen review. The preview is the review surface.
- A PDF export service. The browser's print dialog is the export path.

## Structure

Required regions for a nonempty preview (an empty songbook keeps the add
action, song count and empty state until a song is added):

1. **Control bar** — New sheet, size, columns, Start songbook and Print on a
   single sheet. While the offer is pending, “Combine 2 sheets” replaces
   Start songbook and shows the offered count. On a phone the actions share
   the first row and formatting occupies the second. A songbook keeps
   Add a song and Print all in one row.
   At the song limit, the capacity link replaces Add a song.
2. **Page summary** — paper size, margins, and page count, updated after
   pagination.
3. **Paper** — one or more sheets from the paper-sheet contract.
4. **Flash** — if the server has an outcome for this page.

Optional regions:

- **Songbook offer** — once per visit on the first new standalone sheet
  with at least two sheets collected. Later generated sheets keep only the
  toolbar action until the visitor accepts or dismisses the offer.
- **Songbook binder** — on a songbook, the home above the paper: a heading and
  count, a set-wide format card, and one navigable card per song with its title,
  artist, format summary and current-song marker. Edit list reveals move
  and remove actions. Preview skips the list and opens the first sheet.
- **Songbook capacity** — an optional [inline offer](../components/inline-offer.md)
  between the set-wide controls and the track list. After payment, this
  section shows the upgraded allowance and instructions for saving a PDF.
- **Contents** — an upgraded book starts with one or more
  [paper sheets](../components/paper-sheet.md) listing each song and its
  starting page. Page numbers replace the scan mark throughout the book.
- **Song format dock** — a sticky right sidebar on desktop and a fixed bottom
  bar on phones. It names the song occupying the middle of the viewport
  and carries that song's size and columns controls. Its "All songs" link returns to the binder's format card.
- **Layout status** — a polite status region that reports a save failure; it is
  visually hidden until it has something to say.
- **Library/account offer** — after the paper.
- **Feedback line** — after the paper for a freshly generated sheet.

The control bar, binder, format dock, summary, prompts, and feedback line are
`no-print`. The paper is not.

## Composition

- A single sheet has exactly one size control with the four supported sizes and
  one columns control with One, Two and Auto. A songbook has one pair in the
  binder's format card, where every option applies to the whole set, and one pair
  in the dock, where the option applies to the song in view. Both use the
  segmented-control contract. The dock is the only per-song formatting surface.
- The print action is the bar's only filled action. Do not add "Save PDF" beside
  it; the print dialog provides it.
- Size and column changes apply immediately and repaginate through the preview
  controller. They do not navigate or submit a form. On a songbook the choice is
  saved to the entry in the background; a bulk choice is saved to every entry.
  A bulk control changes only its own dimension, so a set that deliberately
  mixes columns keeps that mix when its size changes.
- Start new sheets on Auto. Remember column overrides per sheet and text
  size across sheets in the browser. Carry
  the sheet’s choice into a new songbook. Added songs inherit the previous
  song’s choice. Recompute Auto at each size for each song. It chooses
  two columns only when they use fewer pages. The whole-book
  control can show Auto even when the songs resolve to different counts.
- Each song reconciles its own size and column count, so one song may print large
  in one column while another prints small in two. A song that outgrows one sheet
  continues onto bare pages in the same format.
- Each card links to its song's first sheet. The current song has an accent
  edge, a "Reading" label and `aria-current` when browsing. Edit list replaces
  the format and reading labels with up, down and remove buttons. Moves save
  immediately. Announce the new position or show a failure without changing
  the displayed order. Confirm removal by song title. Done ends list editing.
- On a phone the dock appears when reading a song and clears on return to
  the binder. Previous and next jump between songs, skipping continuations.
  Shortening a song keeps its controls active.
- The format dock follows the sheet crossing the middle of the viewport. It
  updates its title and selected options as the visitor scrolls, and its controls
  change that song only. Its "All songs" link jumps to the binder's set-wide
  format card, so a whole-book change is still reachable while reading.
- On desktop the dock stays beside the paper while scrolling. On phones the
  shell reserves bottom space so the last sheet can scroll clear of the dock.
  Both layouts hide the dock in print.
- A songbook's binder is one column on a phone and two columns from the desktop
  breakpoint, widening past the paper so the index does not feel squeezed into
  the sheet.
- Starting a songbook from a sheet carries that sheet's current size and column
  count into its first entry. A new song added later inherits the layout of the
  last song in the set.
- A songbook renders its binder before the paper. Removing a song updates the
  set and may change the page count; the summary follows the new render.
- The server decides which offers appear. The songbook suggestion precedes
  the paper, and save and feedback actions follow it. The toolbar and the
  suggestion gather the same sheets in generation order. Dismissing the
  suggestion restores the option to start with only the current sheet.
- When checkout is enabled, new books hold ten
  songs for free. Books made before checkout retain their 25-song allowance.
  One $6.99 purchase unlocks 100 songs on the same shared link. Free printing
  and browser PDF saving remain available even at the limit.
- A return to the preview rebuilds the pages from the original stanzas. Keep
  the latest layout with each source so a browser restoration cannot duplicate
  a contents list or split a stanza a second time.
- The page summary is updated by the controller after measurement; it is not a
  static string.

## Verification

Static:

- Chrome elements carry `no-print`; the paper does not.
- A songbook's control bar has one print action and no size controls.
- The binder's format card has one set-wide size control and one columns control.
- Binder cards have no formatting controls and do link to their sheets.
- A songbook renders one format dock with the song's two controls and an
  "All songs" link.
- Each song starts with a title `h1` followed by its stanzas in DOM order.

Behavioural:

- Changing size changes the paper's lyric variables and page count.
- Changing columns changes the stanza grid and may reduce page count.
- Check Auto on a short song and a long song, change size, then override
  one song manually and reopen the book. The skip link remains keyboard
  accessible on screen and is hidden on every printed page.
- Changing the dock's controls leaves every other song's layout alone.
- The binder's controls change every song and stay active only while all songs
  agree.
- A binder card scrolls to its song and marks that card current.
- Move a song by keyboard and by touch. Verify the order, layouts, contents
  references and page numbers on screen, in print and after reopening. Cancel
  removal and verify the song remains. Check stale moves leave the list intact.
- Each card's format summary follows both per-song and bulk changes immediately.
  A songbook reloads with each entry's saved layout.
- At capacity the add link jumps to the upgrade or removal guidance. Canceling
  checkout preserves the book. A confirmed upgrade removes the purchase button.
- If another tab fills the book during entry, the new sheet still opens on
  its own page with a link back to the full songbook.
- Free books keep their scan marks. Upgraded books include every title and
  artist in the contents, even for a 100-song set with long names. Verify
  that changing columns shifts page references when a song changes length.
- Count the pages in the resulting PDF. Each contents page and continuation
  sheet counts once, and the total matches the preview.
- Scrolling to another song updates the dock's title and pressed options, and a
  dock change leaves every other song's layout alone.
- At 701px and desktop widths, the sidebar stays clear of the paper and below
  the toolbar, even with a long song title. The dock is absent from print.
- At 390px the paper is scaled to the frame and the page does not scroll
  horizontally.
- Printing or saving as PDF hides the bar, summary, prompts, binder, and dock,
  and preserves paper white and print ink.
- The page summary updates after pagination and is announced politely.

Commands:

```sh
bin/rails test test/system/organic_conversion_test.rb
bin/rails test test/system/songbook_contents_test.rb
bin/rails test test:system
```

An intentional violation: a second filled action in the control bar, or screen
chrome appearing in the printed result, must be rejected.
