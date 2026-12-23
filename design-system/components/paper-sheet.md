---
sourcesHash: 1bfecba116a1beaaac0215961552842576b5142d088623b5a61b480f9f799c3f
id: paper-sheet
description: >-
  Render a letter-size lyric sheet in one of four sizes, or a contents page
  for an upgraded songbook. Preview and print share the same paper.
status: discoverable
sources:
  - app/assets/tailwind/application.css
  - app/views/lyrics/show.html.erb
  - app/views/songbooks/show.html.erb
  - app/views/shared/_sheet_mark.html.erb
  - app/helpers/application_helper.rb
  - app/javascript/controllers/preview_controller.js
  - app/javascript/lib/lyric_columns.js
  - app/javascript/lib/lyric_layout.js
  - app/javascript/lib/songbook_contents.js
tests:
  - test/system/best_fit_test.rb
  - test/system/lyric_columns_test.rb
  - test/system/organic_conversion_test.rb
  - test/system/songbook_layout_test.rb
  - test/system/songbook_editing_test.rb
  - test/system/songbook_contents_test.rb
  - test/models/sheet_mark_test.rb
---

# Paper sheet

## When to use

- A generated lyric page or a songbook page: the screen preview and the printed
  result are the same element.
- The sheet is the product's output. Every lyric surface uses it.

## When not to use

- Screen-only summaries, guide content, or the entry form. Those are text on the
  elevation canvas, not paper.
- A printable receipt or a generic document. The sheet's margins, scan mark, and
  lyric sizing are specific to lyrics.
- A single typographic block without a title or stanzas.

## Public API

```erb
<div class="paper-frame" data-preview-target="pageFrame">
  <div class="paper-pages" data-preview-target="pages">
    <article class="paper size-m is-unpaginated" data-preview-page data-preview-song>
      <header class="lyric-header">
        <h1>The Quiet Part</h1>
        <p>Metric Field</p>
      </header>
      <div class="lyrics">
        <section class="stanza">...</section>
      </div>
    </article>
  </div>
</div>
```

- `.paper` is the sheet. It owns `--sheet-width`, `--sheet-height`,
  `--sheet-margin`, the print colours, the serif family, and the four size
  variants.
- `.size-s`, `.size-m`, `.size-l`, `.size-xl` set `--lyric-body-size`,
  `--lyric-line-height`, `--lyric-title-size`, `--lyric-artist-size`, and
  `--stanza-gap`. There is no other supported size.
- `.is-unpaginated` lets the sheet grow past one page on screen until the
  preview controller measures and paginates it. The controller owns page
  splitting and the `--preview-scale` used on phones.
- `.lyrics` is the stanza container. `.cols-2` selects two columns; the
  controller and print layout own the rest.
- `.stanza` preserves the lyric text. Each source line has a `.lyric-line`
  block that balances words across wrapped rows. Only a wrapped continuation
  in two columns takes the `--lyric-continuation-indent` hanging indent.
- `.lyric-header` holds the title `h1` and optional artist `<p>`. The title
  falls back to the application's untitled translation; the consumer supplies
  the resolved title.
- Single sheets and free songbooks use the shared `.sheet-mark` template.
  The controller clones it onto each page, including continuation sheets.
- Upgraded books omit the scan mark. Each `.paper` carries a centered
  `.songbook-page-number` in the bottom margin, outside the text flow.
- `.songbook-contents` uses `.paper.size-m` with a heading and an ordered list.
  Each row has the title, optional artist, dotted leader and a fixed-width
  `.contents-reference` for the first physical page of that song.

## Behaviour and states

- The screen and print appearances are the same promise: paper white, print ink,
  and the same margins. A theme change must not tint the sheet.
- Measure the whole song before choosing page and column breaks. Keep
  stanzas together when they fit. For oversized blocks, compare breaks
  between source lines. A line taller than a column can split within the line.
- Use the fewest pages at the selected size, then prefer fewer wraps and
  similar column heights. Either column can take up to 54% of the width
  after the gutter. Compare the regular and narrow gutters when lines wrap.
  Use compact stanza spacing only to save a page. Reserve 2 CSS pixels of
  vertical clearance for rounding and check the resulting fit.
- Best fit compares one and two columns for the whole song. Use one column
  when page counts tie. Respect a manual column choice on every page.
- Interactivity lives outside the sheet: size, columns, pagination, and print
  are preview-shell controls.
- In an upgraded book, contents sheets precede the songs and count toward the
  page total. Long titles and artists wrap. Move a row to the next contents
  sheet when it no longer fits. Number the pages in DOM order from 1.
- Songs follow binder order. Every layout change recalculates the contents
  references, including shifts caused by continuation sheets.
- `size-m` is the default. Other sizes are chosen only through the segmented
  control.
- Each songbook entry carries its own size and column preference. A song's
  continuation pages keep that entry's format, and changing one entry never
  restyles another.

## Accessibility

- Each sheet is an `<article>`. The opening sheet of each song and each
  contents page have a real `h1`. A continuation needs no repeated heading.
- Keep references readable in the contents list. The repeated page number in
  the margin is `aria-hidden`.
- Stanza text remains selectable, readable, and in DOM order. Two columns do not
  change reading order for assistive technology.
- The scan mark is decorative (`aria-hidden`) and has a visible domain label; a
  screen reader does not need the QR payload.
- Printed contrast is inherent: black ink on paper white, with
  `--print-muted` only for the artist and mark label. Do not use a screen
  status colour on paper.
- The sheet has no focusable elements. Controls around it carry their own
  names and focus states.
