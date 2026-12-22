---
sourcesHash: f0f3198b0e8947c3e83903e4dd1bfcf6fab86697ea716aac879aa46e8dbde042
id: form-errors
description: >-
  Summarise the validation errors of one form in a single announced alert above
  its fields.
status: discoverable
sources:
  - app/assets/tailwind/application.css
  - app/views/shared/_form_errors.html.erb
  - app/helpers/application_helper.rb
  - app/views/lyrics/new.html.erb
  - app/views/feedbacks/new.html.erb
  - app/views/registrations/new.html.erb
  - app/views/passwords/edit.html.erb
tests:
  - test/integration/accounts_flow_test.rb
  - test/integration/feedback_flow_test.rb
  - test/integration/lyrics_flow_test.rb
---

# Form errors

## When to use

- A model rejected the submitted form and the visitor needs the reasons before
  correcting the fields: registration, password reset, feedback.
- Render it once per form, above the first field inside the panel.

## When not to use

- A page-level outcome that is not about the fields. Use [Flash](flash.md).
- A hint that is always present, such as a password length. Use the
  [Field](field.md) hint row.
- A single field's success or helper text.

## Public API

```erb
<%= render "shared/form_errors", errors: @user.errors %>
```

- The partial renders nothing when `errors` is absent or empty.
- Supply the model's `errors`. Each attribute gets one paragraph with
  `id="error-<attribute>"` inside a single `.form-errors` alert. Use one
  summary per page. By default the paragraph lists its full messages.
- The optional `messages` hash maps an attribute to a translated instruction
  when the model message needs more context, as with blank lyrics.
- The panel owns the spacing above the summary; inside an account panel the
  summary sits at the top with no added outer margin.

## Behaviour and states

- The block appears only on a failed submission; there is no success variant.
- It uses `--ui-danger-surface` with a `--border-danger` edge and
  `--ui-danger` text.
- Pair controls with their messages using `field_aria` from the
  [Field contract](field.md). A shared error can describe multiple controls.
- A Turbo response may replace the panel; the summary is part of that render.

## Accessibility

- `role="alert"` announces the summary once when it appears.
- The summary is not a substitute for a field label. The consumer must keep
  labels and the submitted values so the visitor can find the field each
  message refers to.
- Do not focus the summary automatically. The project's form controller may
  choose to move focus; that is behaviour outside this component.
- The error colour is paired with the summary's position and wording; colour is
  not the only cue.
