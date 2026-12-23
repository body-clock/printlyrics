---
sourcesHash: 8454584a5e8754e9c89f4af3134f22ecbb2a13f96472ca280f834473d7cdcfe1
id: setlist-entry
description: >-
  Turn a pasted list of songs into one songbook, showing which matches are
  certain, which are guesses, and what the free book will hold.
status: discoverable
sources:
  - app/views/setlists/new.html.erb
  - app/views/setlists/show.html.erb
  - app/views/setlists/_song.html.erb
  - app/views/setlists/_summary.html.erb
  - app/javascript/controllers/setlist_controller.js
tests:
  - test/integration/setlists_flow_test.rb
  - test/system/setlists_test.rb
---

# Setlist entry

## When to use

- A visitor has two or more song names and wants them printed as one book.

## When not to use

- One song. Use [Lyric entry](lyric-entry.md).
- Reordering or formatting a finished book. That belongs to the binder in
  [Print preview](print-preview.md).

## Structure

1. **Form** — `h1`, one labelled textarea with a hint, one primary submit, and
   the free limit and price below it.
2. **Summary** — progress while lines are looked up, then the number found, the
   number to check, what a free book will hold, and the primary action.
3. **Pause notice** — appears only when lookups fail, with a retry.
4. **Song rows** — number, title, artist and a written state. Fixes sit in a
   disclosure that starts open for a guess or a missing song.

## Composition

- Use the [Account shell](../layouts/account-shell.md) width.
- Every state has words. Color only supports them.
- Say when a match is a guess, and show what the visitor typed beside it.
- Pasting lyrics stays available for every line that is not yet in the book.
- Hide the primary action while lines are being looked up. Show it if lookups
  pause, so an outage never blocks the songs already found.
- A song already in the book is edited there, so its row has no controls.

## Accessibility

- Announce the end of the run once, not every line.
- Answering a row replaces it. Move focus to the new row, and leave focus alone
  when a background lookup replaces a different row.
- Controls in a row are at least `--control-touch` high.

## Verification

- A list with a guess, a missing song and more songs than the free limit reaches
  the offer with the right counts.
- An outage pauses the run, and **Try again** finishes it.
- At 390px nothing scrolls sideways.

```sh
bin/rails test test/integration/setlists_flow_test.rb
bin/rails test test/system/setlists_test.rb
```
