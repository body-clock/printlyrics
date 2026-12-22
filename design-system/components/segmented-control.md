---
sourcesHash: ee1311b767101915c6bc0d6222a73af7c36ddfbacabb68da05067171e0d5f567
id: segmented-control
description: >-
  Let the visitor choose one value from a small fixed set of display options
  for a sheet, one song in a set, or every song, with every option visible at
  once.
status: discoverable
sources:
  - app/assets/tailwind/application.css
  - app/views/shared/_preview_controls.html.erb
  - app/views/lyrics/show.html.erb
  - app/views/songbooks/show.html.erb
  - app/javascript/controllers/preview_controller.js
tests:
  - test/system/best_fit_test.rb
  - test/system/organic_conversion_test.rb
  - test/system/songbook_layout_test.rb
  - test/system/songbook_editing_test.rb
  - test/system/songbook_contents_test.rb
---

# Segmented control

## When to use

- Two to four mutually exclusive display options must stay visible because the
  visitor compares them while looking at the result: lyric size (`S M L XL`) and
  column preference (`1`, `2`, `Best fit`).
- The options have short, unambiguous labels and apply immediately.
- The change is presentational and does not leave the page or submit a form.
- In a songbook, the dock's control changes the song in view and the binder's
  control changes every song. The two scopes are distinct; do not let a
  per-song control update its neighbours.

## When not to use

- A form value that is submitted, such as a feedback reason. Use a select in a
  [Field](field.md).
- Navigation between pages or views.
- More than four options, or options whose labels need explanation. Use a
  select or a separate choice surface.
- A one-off binary action such as "Show punctuation". There is no toggle
  component; a checkbox inside a form is the native answer.
- An irreversible action. Use [Button](button.md).

## Public API

```erb
<%= render "shared/preview_controls",
      size: "m",
      columns: 1,
      scope: "all" %>
```

The partial renders two fieldsets:

```erb
<fieldset class="segmented-control"
          data-preview-layout="size"
          data-preview-layout-scope="<%= scope %>">
  <legend><%= t(".size") %></legend>
  <button type="button"
          class="is-active"
          aria-pressed="true"
          data-action="preview#setSize"
          data-preview-value="m">M</button>
</fieldset>
```

- The root is a `<fieldset class="segmented-control">` with a visible
  `<legend>`; the legend names the dimension being chosen.
- `data-preview-layout` names the dimension (`size` or `columns`).
  `data-preview-layout-scope="all"` scopes the control to the whole set, and
  `data-preview-layout-scope="active"` scopes it to the song in view. A control
  with neither attribute belongs to a single sheet.
- Each option is a native `<button type="button">` with a
  `data-preview-value`. `.is-active` and `aria-pressed="true"` mark the selected
  option; all others carry `aria-pressed="false"`.
- The preview controller owns the state, the paper class, repagination, and the
  background save for a songbook. The partial accepts `size`, `columns`, and
  `scope` locals.
- `.columns-control` is an empty marker class used by markup; it has no styles.
  Do not rely on it for layout.
- The component owns only the visual group. The caller supplies the option
  values, labels, selected value, and the action that consumes it.

## Behaviour and states

- Exactly one option is active at a time. Activating an option is immediate and
  does not submit.
- Best fit (`auto`) is the default when there is no saved column choice.
  It stays pressed when a size change
  results in a different column count. Selecting 1 or 2 turns it off.
- A bulk control is active only while every song agrees. A mixed set leaves every
  option unselected so it cannot claim a format the set does not have.
- A bulk control changes its own dimension only. Applying a size to every song
  must not overwrite a column choice that songs deliberately differ on, and the
  reverse holds too.
- A control scoped to the active song updates its pressed options as the visitor
  scrolls between songs. Its change applies only to that song.
- Contents pages keep their own typography. On an upgraded book, changing
  either control recalculates the page references as the songs reflow.
- The selected option uses `--elevation-sunken` and `--ui-accent` text.
  A sheet uses a `--border-default` selected edge. In both songbook scopes,
  each option has an edge and the selected option has an accent edge and
  underline. Unselected options are transparent and use `--content-secondary`.
- Hover is a `--elevation-sunken` fill without the accent.
- On a single sheet numeric and size options shrink from `--control-icon`
  to `1.9rem` on phones. The Best fit label uses its natural width. Songbook scopes put the legend above the options and fill the
  available width at `--control-touch` height. The desktop sidebar stacks the
  size and columns groups. The binder and phone bar place them side by side
  when they fit, then wrap to keep the 44px targets accessible.
- Keyboard activation is the native button behaviour: Tab reaches each option,
  Enter/Space activates it.

## Accessibility

- The fieldset and legend group the options; do not replace them with a `div`
  and an `aria-label`.
- `aria-pressed` is the state; the visual `.is-active` class alone is
  insufficient.
- The legend is visible and names the dimension ("Size", "Columns"). The option
  labels may be abbreviated because the legend supplies the context.
- Focus uses the global focus ring; do not remove it to tighten the group.
