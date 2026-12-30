---
sourcesHash: 2acc35788532afa4786cbcef311aa72989ae30b29760a8137db248f30c48e898
id: lyric-entry
description: >-
  Let a visitor find a song by search or paste lyrics manually, then generate a
  print sheet, with search failure never removing the manual path.
status: discoverable
sources:
  - app/views/lyrics/_combine_sheets.html.erb
  - app/views/lyrics/_search_results.html.erb
  - app/views/shared/_songbird.html.erb
  - app/assets/tailwind/application.css
  - app/views/lyrics/new.html.erb
  - app/javascript/controllers/lyric_search_controller.js
  - app/controllers/lyrics_controller.rb
tests:
  - test/system/organic_conversion_test.rb
  - test/integration/lyrics_flow_test.rb
---

# Lyric entry

## When to use

- The homepage, signed in or out, with or without a songbook token.
- The visitor arrives with a song title, a source URL they expect to paste, or
  lyrics already copied.

## When not to use

- Editing an already generated sheet. There is no separate edit route; the
  entry form is the editing surface.
- The preview or the library.
- A list of many songs. This pattern creates one sheet per submission. Link to
  [Setlist entry](setlist-entry.md) instead.

## Structure

Required regions, in order:

1. **Intro** — centre the shared songbird with two rising notes above the
   `h1` on a new sheet. Follow it with one paragraph and a short benefits
   list. While adding a song, omit the bird, left-align the intro and show
   the book count and return link in place of benefits.
2. **Search** — section heading with the provider note, a labelled search field,
   and a secondary submit. Results appear directly below the search field.
3. **Divider** — invites pasting on an empty form and review when lyrics
   have already been loaded or returned after validation.
4. **Manual form** — title and artist in a two-field row, the lyrics textarea
   with a required note, and a primary "Preview lyric sheet" or "Add to
   songbook" action. Keep the title and artist side by side. In
   `.entry-actions` connect the link note to the button with `aria-describedby`.
   The action sits to the right on desktop and spans the row above the note
   at 700px and below.

Optional regions:

- **Results panel** — a header with status or error, **Paste lyrics** and
  close, followed by matching songs or recovery actions. Choosing a match
  loads its lyrics into the form.
- **Close matches** — up to three songs above the miss panel, spelling
  suggestions first, under a status that asks whether one of them is right.
  Never present them as results.
- **Loaded notice** — confirms loaded lyrics above the manual form and offers
  **See other matches**. The page moves and gives it focus when lyrics load.
- **Miss panel** — offers another search and an external lookup, followed
  by a feedback form.
- **Setlist link** — one line under search, outside the search form. Omit it
  while adding to a book or when setlists are switched off.
- **Combine sheets** — a quiet text button below the blank form when the
  visit has seen the invitation and left it unanswered. Omit it from search
  and selection responses and while adding to a book.

The explainer and FAQ follow the entry panel and are part of the page, not the
task.

## Composition

- The manual form sets the height below search. When results arrive, make
  the form inert and invisible while keeping its space. The results panel
  uses that space with a `--space-3` gap below the query, a fine rule and
  `--radius-surface` corners. Long results scroll inside the panel.
- Fade in the incoming results or form with `--motion-fast` and `ease-out`.
  Move focus immediately. Skip the fade on initial entry and with reduced motion.
- Keep **Paste lyrics** and close in the sticky header for matches, misses
  and errors. Without JavaScript, render both paths in normal flow so the
  link to the textarea works even when the controller cannot connect.
- Preserve draft fields locally across searches. Never send draft content
  with a query. Choosing a match replaces the draft with the selected lyrics.
- The close control stays private to this panel. It is a native button with
  a translated accessible name, a visible focus ring, a `--control-icon`
  target and a sunken hover fill. Revisit a shared icon button if another
  independent use appears.
- Selecting a result fills the form; it does not create a record. A record is
  created only when the visitor generates the page.
- The miss panel's external lookup opens in a new tab and carries no analytics
  marker, so the query does not reach the destination's URL through this
  application's tracking.
- The manual submit is the one primary action on the page. Search and the miss
  actions are secondary.
- The feedback form inside a miss carries the query as its value and its own
  Turnstile widget. It stays outside both the search and manual forms.
- A songbook token travels in hidden fields on search, result selection, and
  manual submission. Do not drop it when composing a new submit.
- Opening the entry form for a full songbook returns to the book with a
  capacity message before the visitor starts typing. If it fills while the
  form is open, preserve the submitted lyrics as a standalone sheet with a
  link back to the book.

## Verification

Static:

- Both forms are present in the response, and neither is inside the other.
- Every input has a label; the search label may be `sr-only`.
- The page has one `h1` and ordered section headings.

Behavioural:

- A search with results lists them and selecting one fills the manual form
  without creating a lyric.
- On a phone, selecting a song brings the loaded notice and the submit on
  screen. **See other matches** returns to the list without a new search or
  miss event.
- A search with no results shows the miss panel and leaves the manual form
  usable. **Try another search** returns focus to the original editable query.
  A confident title and artist split also offers **Search title only**,
  which submits a new search inside the same frame with any songbook context.
- Submitting the manual form creates the sheet and navigates to the preview.
- Opening or closing a list keeps the query and following explainer in
  place. Escape within search and the close button return focus to the query.
  Editing the query hides stale matches. **Paste lyrics** restores the form
  and focuses the textarea.

Commands:

```sh
bin/rails test test/integration/lyrics_flow_test.rb
bin/rails test test/system/lyric_search_test.rb test/system/organic_conversion_test.rb
```

An intentional violation: hiding the manual form while a search is pending, or
rendering a second form with nested `<form>` tags, must be rejected.
