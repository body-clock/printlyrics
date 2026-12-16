---
sourcesHash: 4e5c44fecae5cc08672658aa29d3e809cc761ffc4adfaa6d84f317c38bcbcce7
id: preview-shell
description: >-
  Arrange the fixed control bar, neutral stage, songbook binder, paper sheets
  with per-song formatting, and optional offers on the print preview.
status: discoverable
sources:
  - app/assets/tailwind/application.css
  - app/views/lyrics/show.html.erb
  - app/views/songbooks/show.html.erb
  - app/views/songbooks/_capacity.html.erb
  - app/views/shared/_preview_controls.html.erb
  - app/views/shared/_sheet_mark.html.erb
  - app/javascript/controllers/preview_controller.js
  - app/javascript/lib/songbook_contents.js
  - app/javascript/controllers/layout_preference_controller.js
tests:
  - test/system/organic_conversion_test.rb
  - test/system/songbook_layout_test.rb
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
     data-action="beforeprint@window->preview#reportPrint
                  resize@window->preview#fitPagePreview
                  afterprint@window->preview#restorePagePreview">
  <%= render "shared/flash" %>

  <nav class="control-bar no-print" aria-label="...">
    <div class="control-inner">
      <div class="control-start">...</div>
      <div class="control-groups">
        <%# A sheet puts size and columns here; a songbook keeps only Print. %>
        <%= render "shared/preview_controls" %>
      </div>
      <button type="button" class="button button-print" data-action="preview#print">...</button>
    </div>
  </nav>

  <p class="page-summary no-print" data-preview-target="pageSummary" aria-live="polite"></p>
  <%= render "shared/sheet_mark" unless @songbook&.upgraded? %>

  <section class="songbook-binder no-print" aria-labelledby="songbook-heading">
    <div class="songbook-binder-head">
      <h1 id="songbook-heading">Your songbook</h1>
      <p class="songbook-binder-count">3 songs</p>
    </div>
    <section class="songbook-format" id="songbook-format">
      <div class="songbook-format-copy">...</div>
      <div class="songbook-format-controls">
        <%= render "shared/preview_controls", scope: "all" %>
      </div>
    </section>
    <% if upgrade_available || @songbook.upgraded? || @songbook.full? %>
      <%= render "songbooks/capacity", songbook: @songbook, upgrade_available: upgrade_available %>
    <% end %>
    <ol class="songbook-tracks">
      <li class="songbook-track" data-preview-binder-song="...">
        <a class="songbook-track-link" href="#song-...">
          <span class="songbook-track-title">...</span>
          <span class="songbook-track-format" data-preview-binder-format>...</span>
        </a>
        <%= button_to "Remove", "...", method: :delete %>
      </li>
    </ol>
  </section>

  <div class="paper-frame" data-preview-target="pageFrame">...</div>

  <aside class="song-format-dock no-print" aria-label="Format the song you are reading">
    <div class="song-format-dock-heading">
      <p class="song-format-dock-title">...</p>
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
- `.control-bar` is fixed, full width, and `no-print`. `.control-inner` uses
  `--layout-toolbar` and `--control-md` actions.
- On a sheet `.control-start` holds New sheet and Start songbook. While the
  songbook offer is visible, the secondary action reads “Combine 2 sheets”
  with the current count and submits the offer form.
  `.control-groups` holds the segmented controls. Print is their sibling so
  it can share the first row with the actions on a phone. A songbook's bar
  contains Add a song and Print all. At the song limit, the capacity link
  replaces Add a song. Formatting lives in the binder and dock.
- `.page-summary` reports paper size, margins, and page count; the preview
  controller updates it and it is `aria-live="polite"`.
- `.layout-status` is a polite status region inside the dock. It becomes
  visible when a layout save fails and clears on the next successful save.
- `.song-format-dock` is a fixed `no-print` bar for a songbook. It names the song
  crossing the middle of the viewport and holds that song's size and columns
  controls. The controller updates the title, the group label, and the pressed
  options as the visitor scrolls and repaginates. Its `.song-format-dock-all`
  link jumps to the binder's `#songbook-format` card.
- The shell adds bottom padding while the dock is present so the last sheet can
  scroll clear of it.
- `.paper-frame` > `.paper-pages` holds the sheets. The controller owns
  pagination, per-song layout, `--preview-scale`, and the frame height.
  Compare the frame and sheet widths at every viewport size. Only the screen
  preview scales down. Printing restores the natural height and letter width.
  Keep original stanzas and current song layouts in an inert template so
  Turbo can paginate the whole book again on Back.
- A songbook adds `.songbook-binder` before the paper. It is `no-print`, widens
  past the paper on desktop, and holds the heading, set-wide `.songbook-format`
  card, and `.songbook-tracks` as one card per song. Cards are links into the
  set; they carry no formatting controls.
- A card gets `.is-current` and `aria-current="location"` while its song is in
  view. Its "Reading" label is hidden otherwise. Its
  `data-preview-binder-format` summary follows the preview, using the shell's
  translated `data-one-column-label` and `data-two-column-label` templates.
- The forms that start a songbook carry the current size and columns from the
  visitor's stored preference. `layout_preference_controller.js` fills their
  hidden fields on connect and again on submit, so the sheet keeps the format it
  was viewed in.
- A songbook's shell carries `data-songbook-size`, `data-songbook-layout-url`,
  and `data-layout-error`; each song source carries `data-preview-size`,
  `data-preview-columns`, and `data-preview-layout-url`.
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
  breakpoint. The dock is the always-reachable per-song control and must not
  become a second bulk control. On a phone the dock wraps its heading above the
  two controls.
- The server determines which offers to render. The shell works with none.

## Accessibility

- The control bar is a `<nav>` with a visible label and native buttons.
- The page summary is a polite live region; it must not be the only way to know
  the page count. The paper itself remains readable.
- Print hides chrome. The document starts with the contents heading in an
  upgraded book and with the song title on free sheets and books.
- The paper is not focusable; controls remain the only tab stops.
- The dock's scrolling title is not a live region: scrolling through a set must
  not announce every song. Its control group carries an `aria-label` that names
  the current song when focus reaches it.
- A binder card is a real link to the song's first sheet. The current card adds
  `aria-current="location"` and a visible "Reading" label, so the state does not
  depend on the accent edge alone.
- `scrollbar-gutter: stable` is deliberate: it keeps the scaled paper from
  changing width when the scrollbar appears.
