---
sourcesHash: 03d57f3623dcaeaaf3eb5e6e82f4155061386c73097c4d32c21a59025701b6d7
id: preview-shell
description: >-
  Arrange the fixed control bar, neutral stage, songbook binder, paper sheets
  with per-song formatting, and optional offers on the print preview.
status: discoverable
sources:
  - app/views/lyrics/_combine_sheets.html.erb
  - app/assets/tailwind/application.css
  - app/views/lyrics/show.html.erb
  - app/views/songbooks/show.html.erb
  - app/views/songbooks/_capacity.html.erb
  - app/views/songbooks/_tracks.html.erb
  - app/javascript/controllers/songbook_list_controller.js
  - app/javascript/lib/songbook_update.js
  - app/views/shared/_preview_controls.html.erb
  - app/views/shared/_sheet_mark.html.erb
  - app/javascript/controllers/preview_controller.js
  - app/javascript/lib/songbook_contents.js
  - app/javascript/controllers/layout_preference_controller.js
tests:
  - test/system/organic_conversion_test.rb
  - test/system/songbook_layout_test.rb
  - test/system/songbook_editing_test.rb
  - test/system/songbook_contents_test.rb
---

# Preview shell

## When to use

- A generated lyric sheet or a songbook: the screen where the visitor checks the
  paper before printing or saving it.
- Any future surface whose main content is the paper sheet.

## When not to use

- The entry form or editing flow. That is the landing shell.
- A guide or account page.
- A page that needs the site header. The preview hides site chrome because its
  own control bar owns the top of the viewport.

## Public API

```erb
<div class="preview-shell"
     data-controller="preview"
     data-action="songbook-list:reordered->preview#reorderSongs
                  beforeprint@window->preview#reportPrint
                  resize@window->preview#fitPagePreview
                  afterprint@window->preview#restorePagePreview">
  <%= render "shared/flash" %>

  <nav class="control-bar no-print" aria-label="...">
    <div class="control-inner">
      <a href="/" class="back-link">...</a>
      <div class="control-groups">
        <%= render "shared/preview_controls" %>
      </div>
      <div class="control-actions">
        <%# Start songbook or combine the sheets collected during this visit. %>
        <button type="button" class="button button-print" data-action="preview#print">...</button>
      </div>
    </div>
  </nav>

  <%= render "shared/sheet_mark" unless @songbook&.upgraded? %>

  <section class="songbook-binder no-print" aria-labelledby="songbook-heading">
    <div class="songbook-binder-head">
      <div>
        <h1 id="songbook-heading">Your songbook</h1>
        <p class="page-summary no-print" data-preview-target="pageSummary" aria-live="polite"></p>
      </div>
      <a href="#songbook-preview" class="back-link">Preview</a>
    </div>
    <section class="songbook-format" id="songbook-format">
      <div class="songbook-format-copy">...</div>
      <div class="songbook-format-controls">
        <%= render "shared/preview_controls", scope: "all" %>
      </div>
      <p class="layout-status" role="status" data-preview-target="bulkLayoutStatus"></p>
    </section>
    <% if upgrade_available || @songbook.upgraded? || @songbook.full? %>
      <%= render "songbooks/capacity", songbook: @songbook, upgrade_available: upgrade_available %>
    <% end %>
    <%= render "songbooks/tracks", songbook: @songbook, upgrade_available: @upgrade_available %>
  </section>

  <div id="songbook-preview" class="paper-frame" data-preview-target="pageFrame">...</div>

  <aside class="song-format-dock no-print" data-preview-target="dock" aria-label="Format the song you are reading">
    <div class="song-format-dock-heading">
      <%# Previous and next buttons for books with multiple songs. %>
      <p class="song-format-dock-title">
        <span data-preview-target="songPosition" data-label="Song %{position} of 3"></span>
        <span data-preview-target="songFormatTitle">...</span>
      </p>
      <a class="song-format-dock-all" href="#songbook-format">All songs</a>
    </div>
    <div class="song-format-dock-controls" role="group"
         data-preview-target="songFormatGroup">
      <%= render "shared/preview_controls", scope: "active" %>
    </div>
    <p class="layout-status" role="status" data-preview-target="layoutStatus"></p>
  </aside>
</div>
```

- The page sets `content_for :body_class, "preview-body"` and
  `content_for :hide_site_chrome, true`.
- `.preview-shell` owns the top padding below the fixed bar and the stage
  padding. The `.preview-body` background is `--elevation-preview`.
- `.control-bar` is fixed, full width, and `no-print`. Its actions use
  `--control-md` on desktop and `--control-touch` on phones.
- On a sheet, `.control-inner` uses `--layout-wide`. New sheet sits on the
  left, `.control-groups` holds the two segmented controls in the middle and
  `.control-actions` pairs Start songbook with Print on the right. On phones,
  move formatting to the second row and keep the action labels visible.
- While a songbook offer is pending, the secondary action reads
  “Combine 2 sheets” with the current count. The toolbar owns the form so
  it remains usable after the one-time invitation.
- A songbook's bar uses `--layout-toolbar` and contains Add a song and
  Print all. At the song limit, the capacity link replaces Add a song.
  Formatting lives in the binder and dock.
- `.page-summary` reports paper size, margins, and page count; the preview
  controller updates it and it is `aria-live="polite"`. On a songbook it sits
  under the heading beside a Preview link to the first sheet, including contents.
- Each formatting group has a polite `.layout-status` region. Show a failed
  save beside the controls that made the change and clear that message on
  the next successful save from those controls.
- `.song-format-dock` is the songbook’s `no-print` panel. It names the song
  crossing the middle of the viewport and holds that song's size and columns
  controls. The controller updates the title, the group label, and the pressed
  options as the visitor scrolls and repaginates. Its `.song-format-dock-all`
  link jumps to the binder's `#songbook-format` card.
- Above 700px the binder spans the desktop grid. Place the dock directly
  after the paper frame in DOM order. It occupies the right column and
  sticks below the toolbar as the visitor scrolls. Stack the two groups and
  allow the sidebar to scroll in short windows. The paper fits the left
  column with print and save actions below it. Only screen preview uses this
  grid. On phones reserve bottom padding so the last sheet clears the bar.
- `.paper-frame` > `.paper-pages` holds the sheets. The controller owns
  pagination, per-song layout, `--preview-scale`, and the frame height.
  Compare the frame and sheet widths at every viewport size. Only the screen
  preview scales down. Printing restores the natural height and letter width.
  Keep original stanzas and current song layouts in an inert template so
  Turbo can paginate the whole book again on Back.
- A songbook adds `.songbook-binder` before the paper. It is `no-print`, widens
  past the paper on desktop, and holds the heading, set-wide `.songbook-format`
  card, and `.songbook-tracks` as one card per song. Cards are links into the
  set. Edit list exposes separate move and remove buttons. The count and Done
  stay below the fixed toolbar while editing a long list. The list dispatches
  `songbook-list:reordered` after a saved move. The preview updates the inert
  sources, printed sheets, contents and numbering to match.
- A card gets `.is-current` and `aria-current="location"` while its song is in
  view. Its "Reading" label is hidden otherwise. Its
  `data-preview-binder-format` summary follows the preview, using the shell's
  translated `data-one-column-label`, `data-two-column-label` and
  `data-best-fit-label` templates.
- A sheet's `data-columns-key` uses a digest of its token to store a manual
  column override in the browser. New sheets start on Auto. The text size
  preference applies across sheets.
- `layout_preference_controller.js` reads the selected size and columns from
  the toolbar on connect and again on submit. Combining sheets from the entry
  form uses the stored text size and Auto.
- A songbook's shell carries `data-songbook-size`, `data-songbook-layout-url`,
  and `data-layout-error`; each song source carries `data-preview-size`,
  `data-preview-columns` (1, 2 or auto), and `data-preview-layout-url`.
- The songbook suggestion and sheet mark precede the paper. Save and
  feedback actions follow it.
- `#songbook-capacity` sits between `#songbook-format` and `.songbook-tracks`
  when an upgrade is available, the book is full, or the book is upgraded.
  At capacity, the toolbar's add link points to this section, where the
  visitor can see how to make room.
- Only an upgraded shell carries `data-contents-heading`. The preview builds
  numbered contents and song pages inside `.paper-pages` and leaves out the
  sheet mark. The summary counts both kinds of pages. The dock follows only
  song pages.

## Composition

- The bar has one print action when there is paper to print. An empty
  songbook keeps Add a song, the count and an explanation. It omits print
  and formatting actions and hides the page summary.
- A sheet has one pair of segmented controls. A
  songbook has one set-wide pair in the binder and one current-song pair in the
  dock. Do not add a second action to the bar that competes with Print.
- The sheet is the content; chrome is `no-print` and must not overlap the paper.
- The shell owns the fixed-bar offset. A child must not add its own top padding
  to clear the bar.
- On a phone a sheet's control bar becomes a two-row grid. A songbook's bar has
  only a navigation link and Print, so it stays one row and its shell top padding
  shrinks with it. The paper is scaled rather than clipped, and the page must
  not scroll horizontally.
- A songbook may render many sheets. Songs follow binder order after any
  contents pages. A binder card jumps to its song, the dock formats the song
  in view, and the binder's format card changes every song.
- The binder is one column on a phone and two columns from the desktop
  breakpoint. While reading, the dock shows the position, title and
  per-song options. On phones the fixed bar appears as the first song reaches the upper
  third of the screen and clears when returning to the list. The heading sits
  above the two groups, with room below for the safe area. Failed layout saves
  stay visible even when the controls are hidden.
- The server determines which offers to render. The shell works with none.

## Accessibility

- The control bar is a `<nav>` with a visible label and native buttons.
- The page summary is a polite live region; it must not be the only way to know
  the page count. The paper itself remains readable.
- Print hides chrome. The document starts with the contents heading in an
  upgraded book and with the song title on free sheets and books.
- Move and remove buttons name their song. Previous and next buttons name the
  direction. Disable moves and jumps at the ends of the list. Give these
  buttons and the Edit list toggle at least `--control-touch` in each dimension.
- The paper is not focusable; controls remain the only tab stops.
- The dock's scrolling title is not a live region: scrolling through a set must
  not announce every song. Its control group carries an `aria-label` that names
  the current song when focus reaches it.
- A binder card is a real link to the song's first sheet. The current card adds
  `aria-current="location"` and a visible "Reading" label, so the state does not
  depend on the accent edge alone.
- `scrollbar-gutter: stable` is deliberate: it keeps the scaled paper from
  changing width when the scrollbar appears.
