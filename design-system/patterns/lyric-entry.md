---
sourcesHash: eed84ee415e49dedae56949fa217512c62963618f8769315eff3c5b0ec96508e
id: lyric-entry
description: >-
  Let a visitor find a song by search or paste lyrics manually, then generate a
  print sheet, with search failure never removing the manual path.
status: discoverable
sources:
  - app/views/lyrics/_combine_sheets.html.erb
  - app/views/lyrics/_search_results.html.erb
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

1. **Intro** — `h1`, one paragraph and a short benefits list. When adding a
   song, replace the benefits with the songbook count and return link.
2. **Search** — section heading with the provider note, a labelled search field,
   and a secondary submit. Results appear in the panel attached to the
   composer.
3. **Divider** — invites pasting on an empty form and review when lyrics
   have already been loaded or returned after validation.
4. **Manual form** — title and artist in a two-field row, the lyrics textarea
   with a required note, and a primary "Preview lyric sheet" or "Add to
   songbook" action. Explain who can use the resulting link at the action.

Optional regions:

- **Results panel** — a header with status/error and close, a list of matching
  songs, and a miss panel. Each match is a submit that loads the lyrics into the
  form.
- **Close matches** — up to three songs above the miss panel, spelling
  suggestions first, under a status that asks whether one of them is right.
  Never present them as results.
- **Loaded notice** — confirms loaded lyrics above the manual form and offers
  **See other matches**. The page moves and gives it focus when lyrics load.
- **Miss panel** — offers another search, then an external lookup and an
  anchor to the manual textarea, followed by a feedback form.
- **Setlist link** — one line under search, outside the search form. Omit it
  while adding to a book or when setlists are switched off.
- **Combine sheets** — a quiet text button below the blank form when the
  visit has seen the invitation and left it unanswered. Omit it from search
  and selection responses and while adding to a book.

The explainer and FAQ follow the entry panel and are part of the page, not the
task.

## Composition

- Search and manual entry are alternatives that must both remain available.
  A failed, empty, or unreachable search must never hide or disable the manual
  form.
- The search results panel is inside the `lyric_entry` Turbo frame and is
  positioned relative to the composer. It does not push the form down.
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
- Escape and the close button return focus to the composer. Clicking or
  focusing outside dismisses the panel. Paste lyrics focuses the textarea.

Commands:

```sh
bin/rails test test/integration/lyrics_flow_test.rb
bin/rails test test/system/organic_conversion_test.rb
```

An intentional violation: hiding the manual form while a search is pending, or
rendering a second form with nested `<form>` tags, must be rejected.
