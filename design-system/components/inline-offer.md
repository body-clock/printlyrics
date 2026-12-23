---
sourcesHash: 41ebdddabeb980ee4163123f70e2590c6f04bbf840735abed14ff756f372d031
id: inline-offer
description: >-
  Offer one optional next step tied to a result or visit, such as keeping a
  sheet, gathering sheets into a songbook, upgrading that book, or reporting
  a print problem.
status: discoverable
sources:
  - app/assets/tailwind/application.css
  - app/views/shared/_account_prompt.html.erb
  - app/views/shared/_library_prompt.html.erb
  - app/views/shared/_songbook_prompt.html.erb
  - app/views/shared/_feedback_prompt.html.erb
  - app/views/songbooks/_capacity.html.erb
tests:
  - test/models/songbook_capacity_test.rb
  - test/system/organic_conversion_test.rb
  - test/system/accounts_test.rb
---

# Inline offer

## When to use

- The visitor has generated one or more sheets and can take a related action.
- The offer can be declined without losing the result.
- Place save and feedback actions under the paper. The songbook suggestion
  relates to earlier sheets and sits above the paper in the preview.

## When not to use

- The visitor must decide before continuing. There is no modal or blocking
  prompt component; use page copy instead.
- The outcome is a server status or an error. Use [Flash](flash.md).
- The offer is unrelated to the current sheet or visit.
- The offer has already been dismissed for this visit. Visibility is
  server-owned; do not re-render it client-side.

## Public API

The partials share one visual role.

```erb
<%= render "shared/account_prompt", item: @lyric, surface: "sheet" %>
<%= render "shared/library_prompt", item: @lyric %>
<%= render "shared/songbook_prompt" if @show_songbook_offer %>
<%= render "shared/feedback_prompt", page_key: @generated_page_key %>
<%= render "songbooks/capacity", songbook: @songbook, upgrade_available: upgrade_available %>
```

- **Account offer** (`.account-prompt`): title, body, a primary save action,
  and a `.button-text` dismiss. `surface` is required and is either `sheet` or
  `songbook`. It labels the analytics property and selects the copy.
- **Library offer** (`.library-prompt`): a one-line signed-in save, a
  "already saved" line, or a "library is full" line. The save action is
  secondary. No dismiss is needed because the visitor already has an account.
- **Songbook offer** (`.songbook-prompt`): one message with `role="status"`, a
  primary "Make a songbook" action, and a compact dismiss button. The server
  shows it once per visit on the first eligible standalone preview. Its action
  submits the toolbar’s `#songbook-offer` form, which also works on its own
  when the invitation is absent. Turbo leaves the invitation out of snapshots.
- **Feedback line** (`.feedback-prompt`): one line of copy and a link to the
  feedback page. It only renders when `page_key` is present.
- The **songbook upgrade** uses the binder's `.songbook-format` layout. A
  secondary button shows the one-time $6.99 price and opens Stripe Checkout.
  The copy explains that this book can hold 100 songs and that anyone with the
  link can edit it. Keep the print action available throughout. When songs from
  a pasted setlist are waiting, the heading and button count them and the button
  is primary, because adding them is what the visitor came to do.

All variants are `no-print` and follow the width of their sheet, panel, or binder.

## Behaviour and states

- An offer never auto-dismisses and never steals focus.
- Dismiss sends a request; the visit stores the answer, so the offer disappears
  on the next server render for the rest of the visit.
- Both the songbook and account offers use `.button-text` for dismissal.
  The shared 24px target keeps the secondary action usable in a compact row.
- A prompt is not interactive until its server condition is true. Do not hide
  or reveal it with client-side state.
- When checkout is enabled, show the upgrade from the second song in a free
  book. At the limit, explain how to make room by removing a song. A full book
  still prints free.
- After payment is confirmed, replace the offer with the upgraded song count
  and directions for saving a PDF. Returning from checkout alone grants no
  upgrade. A visitor who cancels can continue using the same book.
- On a phone the sheet-width prompts shrink to the viewport.

## Accessibility

- The gathering message uses `role="status"`. The capacity section takes
  its accessible name from its heading. Other prompts need no live region.
- Every action names its outcome: "Save this sheet", "Make a songbook",
  "Remove…", "Send feedback". A dismiss action is labelled by its visible text
  or an `aria-label` on the containing form.
- Do not make the whole strip clickable; the action is a real button or link.
- Keep DOM order consistent with the visible order of the offers and paper.
- Place the upgrade button after the songbook count and set-wide controls.
