# PrintLyrics design

This file is the entrypoint for anyone changing how PrintLyrics looks: an
engineer, a designer, or an agent. It states the visual intent, the shared
rules, and where each value lives. Product requirements stay in
[PRODUCT.md](PRODUCT.md); component use lives in the contracts under
[`design-system/`](design-system/COMPONENTS.md).

Authority, in order:

1. `PRODUCT.md` for what the product is and who it serves.
2. This file for visual direction and cross-cutting rules.
3. A component, layout, or pattern contract for when and how to use that entity.
4. The token block in
   [app/assets/tailwind/application.css](app/assets/tailwind/application.css)
   for values.

When two sources disagree, treat the disagreement as a defect and record it in
[the gap journal](design-system/gaps.md). Do not silently pick one.

## Intent and shared rules

The screen should feel like a clean notebook ready for work. The printed sheet
is the finished page. Use warm paper, dark ink and a single moss accent to
guide the eye from finding a song to reviewing the words and printing.

### The notebook language

- **Paper.** Start with a continuous cream canvas and an open reading column.
  Use a bordered surface for a distinct task or group of choices. Search
  results and manual entry take turns in the same space below the query.
  Keep the surrounding page still. Keep guides and entry free of enclosing
  cards. In dark mode use charcoal paper and pale moss.
- **Ink.** Set titles in Georgia with close spacing. Use the system sans for
  instructions and controls. Keep the writing and the preview in serif type.
  Use italics and one hand-drawn underline for the object of the homepage
  heading. Elsewhere a plain heading is enough.
- **Moss.** Use dark moss for the mark, links and the main action. The pale
  tint groups related choices and the search action. Keep status messages
  explicit, with their own success and error roles.
- **Writing.** A bottom rule pairs the two short metadata fields. The blank
  lyrics area shows a faint dot grid until focus. It stays clear while it
  contains text. Other fields keep full edges.
- **Edges.** Give every control the same soft corners. A surface that holds
  controls takes a wider curve. Paper and writing rules stay square.
- **Illustration.** The singing bird introduces a new sheet. Omit it while
  adding to a book, on account and guide pages, and throughout preview and
  print. Use a single line colour, open space and rounded strokes. Keep
  all illustration out of accessible names.
- **Voice.** Name the task in sentence case. “Find a song” and “Preview
  lyric sheet” describe what comes next. Explain link visibility at the
  action. Keep benefits brief and never put a sign-in step before printing.

### Identity

The [mark](docs/mockups/songbird.svg) is a right-facing songbird with a single
cut for the wing. Pair it with
the bold Georgia wordmark in the [site header](design-system/components/site-header.md).
Keep the silhouette solid and the wing cut open. Above the new-sheet heading
and on the sharing card, add two small notes rising from its beak. Use the
same silhouette at both sizes, without eyes, outlines or feather details.
The wordmark supplies the accessible name. Use the mark alone on a solid moss
square for browser and installed-app icons. The [favicon](public/favicon.svg)
uses a larger drawing than the [maskable icon](public/icon.svg) so it remains
legible at 16px. The [social card](public/social-card.svg) carries the same
wordmark and bird. Update the corresponding PNGs and ICO when the art changes.

The [notebook studies](docs/mockups/notebook.html) and
[logo studies](docs/mockups/logos.html) are design references. The live
components and token catalogue below define production behaviour.

### Static errors

The 400, 404, 406, 422 and 500 pages in `public/` work without Rails,
JavaScript or a compiled asset bundle. The [bird on a staff](public/error-songbird.svg)
introduces a status code, one plain-language heading, a recovery step and a
link home. Keep the illustration decorative. The [static stylesheet](public/error.css)
mirrors the canvas, text, accent and control radius in both themes. Like the
icons, these files use sRGB equivalents so older browsers can display them.

### Shared rules

- **The lyrics and the print result come first.** Product chrome, prompts, and
  navigational flourishes never push the sheet or the form out of the way.
- **Preview and print are one promise.** A change to `.paper` must be checked in
  the browser preview and in the printed or PDF result. Screen-only styling must
  not leak into `@media print`.
- **One navigation surface.** The site header is the only global navigation and
  the footer holds the guides, feedback, retention note, and version. Do not
  repeat the same links in page bodies.
- **One system, not page-specific styles.** An element that appears on more than
  one page uses a contract in `design-system/` or the token catalogue. Do not
  copy a block of CSS into a page because it is faster.
- **Calm by default.** No glass effects, decorative colour washes, oversized
  marketing copy, novelty controls, or colour used only for ornament.

Recommendations:

- Prefer an existing contract and its variants before composing a new pattern.
- Keep status communication readable without colour: pair a status colour with a
  mark, label, or copy.
- Leave whitespace at section boundaries rather than adding rules. A horizontal
  line is a structural decision, not a default separator.

### North-star surfaces

There is no separate Figma or Storybook source. The reference implementation is
the shipped interface, and these four surfaces define the visual bar:

- `/` — entry: serif display, warm canvas, one moss accent, search and manual
  entry as equals.
- `/print-lyrics-on-one-page` and `/print-a-songbook` — public guides: a readable
  column, numbered steps, native disclosures, one closing action.
- `/account/new` — account panel: one bordered surface, Google first, email as
  the quiet fallback.
- A generated `/lyrics/:token` — preview: chrome recedes, the paper is the
  subject, and the printed PDF matches the screen sheet.

When a new surface is ambiguous, match the nearest north-star surface rather
than inventing a page-local treatment.

## Design-system sources

- Tokens and themes:
  [app/assets/tailwind/application.css](app/assets/tailwind/application.css).
  The `:root` block is the catalogue; the dark override is the same catalogue
  under `prefers-color-scheme: dark`.
- Components: [index](design-system/COMPONENTS.md).
- Layouts: [index](design-system/LAYOUTS.md).
- Patterns: [index](design-system/PATTERNS.md).
- Product intent: [PRODUCT.md](PRODUCT.md).
- Migration map and adoption rules:
  [design-system/MIGRATION.md](design-system/MIGRATION.md).
- Live checks: the routes in [Verification](#verification).

There is no Storybook and no icon package. The contracts name the ERB partials,
CSS classes, and Stimulus controllers that implement each entity.

## Foundations

### Colour

Four groups, each with one job. A colour belongs to exactly one group; if a new
need does not fit a group, it is a gap, not a new token by improvisation.

| Group | Tokens | Job | Constraint |
| --- | --- | --- | --- |
| Elevation | `--elevation-canvas`, `--elevation-surface`, `--elevation-sunken`, `--elevation-preview`, `--elevation-shadow-card`, `--elevation-shadow-notice` | The page, raised panels, recessed fills, the preview stage, and the two shadow depths. | Never use an elevation token as text or as an interactive accent. |
| Content | `--content-primary`, `--content-secondary`, `--content-placeholder`, `--content-on-accent` | Text and glyphs: primary copy, secondary/meta copy, input placeholders, and text on an accent fill. | Text on a surface must meet 4.5:1. `--content-secondary` is the lightest text allowed for body-sized copy. |
| UI | `--ui-accent`, `--ui-accent-hover`, `--ui-focus`, `--ui-primary`, `--ui-on-primary`, `--ui-success`, `--ui-success-surface`, `--ui-danger`, `--ui-danger-surface` | Interactive identity, focus rings, the primary action fill, and success/danger status pairs. | `--ui-accent` is the only brand accent. Never use accent for a passing state; success has its own green. |
| Border | `--border-default`, `--border-control`, `--border-control-hover`, `--border-grid`, `--border-accent`, `--border-success`, `--border-danger` | Rules between content, control edges, decorative writing dots, and tinted status edges. | `--border-default` is decorative and must not be the only boundary of a form control. Use `--border-control` there. |

Colours are written in OKLCH. This is the rule that lets an agent extend the
palette without guessing: hold the hue and lightness, step the chroma, and the
new shade already belongs to the family. Do not add a hex value, an `rgb()`, or
a one-off `oklch()` outside the token block. A shade that a component needs but
the shared catalogue does not have is a gap.

Contrast evidence for the shipped values (WCAG 2.x relative luminance; 4.5:1 for
text, 3:1 for non-text indicators):

| Pair | Light | Dark | Minimum |
| --- | --- | --- | --- |
| `content-primary` on `elevation-canvas` | 13.55 | 14.92 | 4.5 |
| `content-primary` on `elevation-surface` | 14.10 | 13.51 | 4.5 |
| `content-secondary` on `elevation-canvas` | 6.55 | 8.08 | 4.5 |
| `content-secondary` on `elevation-surface` | 6.82 | 7.32 | 4.5 |
| `ui-accent` on `elevation-canvas` | 7.99 | 9.78 | 4.5 |
| `ui-accent` on `elevation-sunken` | 6.90 | 7.35 | 4.5 |
| `content-on-accent` on `ui-accent` | 8.22 | 10.46 | 4.5 |
| `ui-success` on `ui-success-surface` | 5.42 | 7.99 | 4.5 |
| `ui-danger` on `ui-danger-surface` | 5.44 | 7.76 | 4.5 |
| `ui-focus` against `elevation-canvas` | 4.83 | 8.94 | 3 |
| `border-control` against `elevation-canvas` | 3.65 | 4.58 | 3 |

Rules:

- Use semantic tokens only. Never write a raw colour in a component.
- Use `--border-default` for separators and `--border-control` for anything a
  visitor must perceive as an input edge. The default border is intentionally
  quiet and does not meet non-text contrast.
- The focus ring is always opaque `3px var(--ui-focus)` with `2px` offset. A
  translucent ring can fall below 3:1.
- Dark mode is automatic. Do not add a `.dark` class or a second colour set.
- The layout's `theme-color` meta mirrors `--elevation-canvas`. Update both
  values together. The web app manifest uses the light canvas as its
  background and moss as its theme. Static brand exports and browser metadata
  use sRGB equivalents of the tokens. Application CSS stays in OKLCH.
- Print uses `--print-paper`, `--print-ink`, `--print-muted`, and
  `--print-rule`. Screen elevation and status colours never reach paper.

### Typography

Families:

- `--font-sans`: the system UI stack. Controls, body copy, labels, and meta.
- `--font-serif`: Georgia with a Times fallback. Page titles, brand, lyric
  titles, and the lyric body on paper.

Six sizes and four weights. Every size has one job; a new size is not a design
decision, it is a system defect.

| Token | Size | Job | Do not |
| --- | --- | --- | --- |
| `--text-display` | `clamp(2rem, 5vw, 2.75rem)` | The `h1` of a page: entry, guide, account, library. | Use for section headings or marketing copy inside a page. |
| `--text-heading` | `1.5rem` | Section headings, entry divider and desktop wordmark. | Use for card titles or dense form sections. |
| `--text-title` | `1.25rem` | Card, step or answer titles and mobile wordmark. | Use for an action label. |
| `--text-body` | `1rem` | Running prose, introductions, textareas. | Use for controls or metadata. |
| `--text-label` | `0.85rem` | Interactive labels, field labels, buttons, card actions, prompt titles. | Use for paragraphs longer than one sentence. |
| `--text-meta` | `0.75rem` | Eyebrows, dividers, timestamps, counts, footer, helper text, tertiary actions. | Use for body copy or a primary action. |

Weights: `--weight-regular: 400` (prose), `--weight-medium: 500` (serif display
and titles), `--weight-semibold: 600` (printed lyric title, selected track),
`--weight-bold: 700` (labels, eyebrows, actions). No 650/750/800 intermediates.

Leading: `--leading-display: 1.08` for display serif, `--leading-heading: 1.2`
for card titles, `--leading-body: 1.5` for prose, `--leading-label: 1.35` for
multi-line labels, `--leading-compact: 1` for single-line buttons and icons.

Use `--tracking-brand` (−0.045em) for the wordmark and `--tracking-display`
(−0.035em) for screen headings. Uppercase metadata uses `--tracking-eyebrow`
(0.09em) or `--tracking-divider` (0.08em). The physical sheet label keeps
`--tracking-print-mark` (0.01em) independently of screen typography.

Rules:

- A button label uses `--text-label`. There is no second button size.
- Sentence case for labels and headings; uppercase only for eyebrow/divider
  meta text with its tracking token.
- Do not load a web font. The system stack is deliberate: it keeps the product
  fast and the print preview honest.

### Spacing

A 4px scale for padding, margin, and gap:

| Token | rem | px | Use for |
| --- | --- | --- | --- |
| `--space-0-5` | 0.125 | 2 | Hairline nudges: result title/subtitle, meter dots. |
| `--space-1` | 0.25 | 4 | Tight inline gaps, icon-to-label. |
| `--space-1-5` | 0.375 | 6 | Compact rows and small control padding. |
| `--space-2` | 0.5 | 8 | Default inline gap, compact padding. |
| `--space-3` | 0.75 | 12 | Control padding, card internals, paragraph gaps. |
| `--space-4` | 1 | 16 | Default component gap, form grid gap. |
| `--space-5` | 1.25 | 20 | Panel and card padding. |
| `--space-6` | 1.5 | 24 | Panel padding, section internals. |
| `--space-8` | 2 | 32 | Section separation, generous panel padding. |
| `--space-10` | 2.5 | 40 | Page-shell top padding on reading pages. |
| `--space-12` | 3 | 48 | Entry/account top padding, guide-step indent. |
| `--space-14` | 3.5 | 56 | Separation before a major page footer block. |

Rules:

- Padding, margin, and gap use the scale. Do not introduce a new spacing value.
- Control heights, widths, fixed offsets, and physical print measurements are
  component dimensions, not spacing. Use `--control-*`, `--layout-*`, or the
  print tokens; keep a local value only when it is genuinely geometric.
- Vertical rhythm is owned by the layout or pattern, not by the child component.
  A component does not add outer margins to position itself.

### Radius

| Token | Value | Job |
| --- | --- | --- |
| `--radius-control` | 10px | Fields, buttons, links with borders, segments and selectable rows. |
| `--radius-surface` | 15px at default text size | Cards, result panels, alerts, toolbars and the combined search frame. |
| `--radius-meter` | 2px | Capacity meter marks only. |
| `--radius-full` | 50% | Spinners and circular status marks. |

Choose by role, independent of control height or emphasis. The search frame
adds its inset (`--space-1`) and 1px border to the button radius so both
curves share a centre. Use square edges where a surface meets the viewport,
on the printed sheet and on unboxed rules like the title and artist lines.

### Elevation

| Token | Job |
| --- | --- |
| `--elevation-canvas` | The page background. One per page. |
| `--elevation-surface` | A raised panel, card, toolbar, or control fill. |
| `--elevation-sunken` | A recessed fill: hover, selected segment, miss panel. |
| `--elevation-preview` | The neutral stage behind the paper. |
| `--elevation-shadow-card` | The printed sheet resting on the stage. |
| `--elevation-shadow-notice` | The fixed song formatting dock. |

Reserve shadows for the sheet and fixed dock. Separate search results
from the canvas with a rule and spacing.

### Icons

- No icon library. Icons are inline SVG (bird, search, link, arrow and sheet mark) or single text glyphs
  (`←`, `+`, `↗`, `×`, `✓`, `!`, `G`).
- A decorative glyph or SVG carries `aria-hidden="true"`. A control whose only
  content is an icon carries an accessible name (`aria-label` or visible text).
- Glyph size follows the text it accompanies, or `--icon-md` for a standalone
  icon control. Icon-only controls use `--control-icon` as their box.
- Do not add a dependency for an icon that a glyph or a 24px path can express.
- The sheet mark is physical: it is sized in inches and printed. Do not restyle
  it as a screen icon.

### Motion

- Use `--motion-fast` (160ms) with `ease-out` for colour, border and background.
- When switching between search results and the lyrics form, fade the incoming
  content from 25% opacity over the same interval. Keep the query still.
- The search spinner uses `--motion-spin` (700ms, linear).
- With reduced motion, switch instantly and stop the spinner.
- Keep initial page loads, layout, position and paper motionless.

### Print

The sheet is letter paper: `--sheet-width: 8.5in`, `--sheet-height: 11in`,
`--sheet-margin: 0.75in`. The paper background is `--print-paper`, its text is
`--print-ink`, and its secondary text and rules are `--print-muted` and
`--print-rule`.

Rules:

- A printed sheet always uses paper white and print ink, independent of the
  screen theme. `@media print` resets the page background.
- Lyric sizes are component tokens on `.paper` (`--lyric-body-size`,
  `--lyric-title-size`, `--lyric-artist-size`, `--lyric-line-height`,
  `--stanza-gap`) and are expressed in `pt` or `em`. The size variants
  (`size-s`, `size-m`, `size-l`, `size-xl`) are the only supported sizes.
- Balance the words within each wrapped lyric line. In two columns, indent
  continuation rows by `--lyric-continuation-indent` (1.3em). Use
  `--lyric-gutter` (0.48in) or `--lyric-narrow-gutter` (0.36in). Stanza
  spacing may tighten to 75% of its usual value to save a page. Default to
  Auto on every new sheet. Auto compares column counts
  at the chosen size and keeps one column on a tie.
- Screen chrome carries `no-print`; the paper does not.
- A change to preview typography must be checked against the PDF/print result.

## Layout and adaptation

| Token | Width | Surface |
| --- | --- | --- |
| `--layout-landing` | `40rem` | Entry and manual form |
| `--layout-reading` | `46rem` | Guides |
| `--layout-library` | `60rem` | Saved-items grid |
| `--layout-wide` | `62rem` | Site header, footer and single-sheet control bar |
| `--layout-toolbar` | `76rem` | Songbook control bar |
| `--measure-prose` | `39rem` | Long-form copy inside a shell |
| `--measure-panel` | `32rem` | Account pages, panels and forms |

- The single responsive breakpoint is `700px`. Below it, the header hides its
  one-item nav, card grids collapse to one column and the preview control bar
  becomes a two-row grid. Title and artist keep equal columns. The lyric
  submit fills the row above its link note.
- The header keeps one height across pages. Every header item occupies
  `--control-xs`; do not let one page's controls make the band taller.
- Standalone controls target at least 24px; the back link and the search header
  reserve `--control-touch` (44px). Footer navigation and account links are
  standalone controls even when their labels look like text.
- No page may scroll horizontally at 320px. The paper is wider than a phone by
  design; the preview scales it with `--preview-scale` rather than clipping the
  page.
- Print output is letter, `@page { size: letter; margin: 0; }`.

## Components, layouts and patterns

- [Components](design-system/COMPONENTS.md): button, field, flash, form errors,
  segmented control, inline offer, library card, paper sheet, site header.
- [Layouts](design-system/LAYOUTS.md): site shell, account shell, guide shell,
  preview shell.
- [Patterns](design-system/PATTERNS.md): lyric entry, print preview, account
  access, saved library.

Contract statuses follow the shared model:

- `discoverable` — implemented and eligible for new work.
- `hidden` — managed but not available for new selection.
- `deprecated` — excluded from new work; preserve existing calls until migrated.

A UI element with no contract is `unmanaged`. You may inspect its code as a
fallback after the managed indexes show no fit, but you must report that the
choice is unmanaged. Do not invent a contract for it unless you are doing
design-system work.

## Agent rules

Before writing UI code:

1. Read this file and the relevant contract.
2. Search the indexes for an existing component, layout, or pattern that solves
   the request. Reuse it before composing a new variant.
3. Use the documented classes and partials. Do not restyle a component from the
   caller with one-off CSS or utility classes.
4. If the request needs a value the system does not have, use the nearest
   existing role and record the gap. Do not add a colour, size, radius, shadow,
   or spacing value in the page.

Never:

- Add a raw colour, font size, font weight, radius, or shadow outside the token
  block.
- Add a one-off button height or a second primary-action colour.
- Use an elevation token as text, or a content token as a large fill.
- Make a printed surface depend on the screen theme.
- Change a shared class for one page's local need.
- Edit `design-system/COMPONENTS.md`, `LAYOUTS.md`, or `PATTERNS.md` by hand;
  they are generated from contracts.

When a contract and the implementation disagree, the implementation is evidence
of a defect, not permission to rewrite the promise. Record the gap and fix the
implementation in design-system work.

## Verification

Run the checks that cover the change:

```sh
bin/rails tailwindcss:build          # token/CSS syntax and asset build
bin/rails test                       # application behaviour
bin/rails test:system                # browser and print surfaces
bin/rails assets:precompile          # production asset path
```

Browser surfaces worth checking after a visual change, at 390px and 1280px, in
light and dark mode:

- `/` — entry form, search, explainer, FAQ.
- `/print-lyrics-on-one-page` and `/print-a-songbook` — guide shell and prose.
- `/session/new` — account shell, panel, fields, Google button.
- A generated `/lyrics/:token` — control bar, paper, prompts, and the printed or
  PDF result at all four size variants.

Contract checks:

```sh
node design-system/scripts/generate-indexes.mjs --check .
node design-system/scripts/check-contract.mjs --kind component \
  --inventory design-system/COMPONENTS.md \
  --inventory design-system/LAYOUTS.md \
  --inventory design-system/PATTERNS.md \
  design-system/components/*.md
```

Run the matching command for `layouts` and `patterns`. After reviewing a
contract whose sources changed, regenerate its source snapshot with
`--update-sources-hash`. These scripts need Node; they are documentation checks
and are not part of the asset pipeline.

Contrast values in this file were computed from the OKLCH token values using the
WCAG 2.x relative-luminance formula. If a palette token changes, recompute the
affected rows and update this table in the same change.

## Migration

The system replaced the original ad-hoc palette, type sizes, and radii without a
transitional alias layer. The old-to-new map, the intentional visual changes,
and the rules for touching an unmigrated value are in
[design-system/MIGRATION.md](design-system/MIGRATION.md).

## Gaps and decisions

Open gaps: [journal](design-system/gaps.md). Closed entries:
[archive](design-system/gaps-archive.md).

Independent quality gates are not a project requirement. Verification follows
the repository's commands above and the task's explicit scope.
