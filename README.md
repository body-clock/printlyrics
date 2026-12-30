# PrintLyrics

PrintLyrics finds songs through LRCLIB and turns their lyrics into shareable,
print-optimized lyric sheets. Manual lyric entry is also supported. It is a
Rails 8.1 application built with Hotwire, Tailwind CSS, SQLite, and a small
amount of Stimulus for preview controls.

## Requirements

- Ruby 4.0.10
- SQLite 3
- Node.js 22.13+ on the 22.x line or Node.js 24+ with npm for ESLint and
  `bin/ci`. Running Rails and building assets still use importmaps without Node.

## Setup

```sh
bin/setup
bin/dev
```

The application runs at `http://localhost:3000`.

## Tests

```sh
bin/rails test
bin/rubocop
bin/brakeman --no-pager
bin/rails assets:precompile
```

To lint Stimulus controllers and their helpers, install the locked development
dependencies and run ESLint. Repeat the install when the lockfile changes.

```sh
npm ci --ignore-scripts
npm run lint
```

## Song Search

Song search uses the public LRCLIB API. Selecting a result fills the editable
form. The app saves a lyric sheet and its sourced song only when the user
generates the print page. Answered searches and selections are cached for
an hour (an empty answer for five minutes), so a repeated query or a song picked
again does not reach the source twice. A stale copy of every answered query and
selection is kept for a week and served when LRCLIB is unavailable, so a
repeated search still works during an outage.

When the first search misses, `SongQuery` tries alternate spellings, spacing
and numbers before broader searches. Each process builds a spelling index
on demand from the 20,000 most recently verified `Song` records and refreshes
it after ten minutes. Only LRCLIB titles and artists enter the index. Pasted
lyrics, edits and feedback stay out of it.

The index checks the rarest matching word first. If none of its songs fit
the whole query, it tries the other matching words. A spelling correction
needs another matching term from the same song.

The matcher can recover missing spaces when the complete title matches,
including common words. It allows one edit involving a three-letter word
when the rest of the title matches in order and includes two distinct,
significant words. Numbers and common words cannot supply the typo. Latin
accent variants still require every significant word to match and distinct
evidence from both title and artist. These checks preserve the source spelling.
With no verified songs, the other searches still work. LRCLIB supplies every
match, and the same ten-query limit and time budget apply.

Cleanup trims words such as "lyrics" from the ends of a query, along with a
bracketed running time. "Song", "songs", "music" and "video" stay when nothing
else would identify the song, so "Your Song" and "Song 2" are searched as typed
and must match the whole title in order.

A busy source is retried with jittered backoff inside the visitor's search
budget: a 429, 500, 502, 503, or 504 answer and a transport failure get up to
three attempts, honoring `Retry-After` when LRCLIB sends it. Once those
attempts are spent, a rate limit or overload answer ends the search ladder
rather than asking every alternative the source would also refuse. A malformed
payload or any other status the client does not expect is not retried and is
reported as a handled error.

A miss can list up to three close matches, and is still recorded as a miss.
Neither kind sends LRCLIB another request until the visitor picks one:

- **Spelling suggestions** come first. `SongQuery::Suggestions` compares the
  query with the verified songs in the spelling index, and every word has to fit
  one song's title and artist. A word of five letters or more can be one edit
  away. A shorter word, a second edit or an unfinished last word is allowed once,
  beside another word that matches exactly. Ties go to the song printed most.
- **Source records** follow when the visitor typed a whole title but something
  else in the query didn't fit, such as a misspelled artist. Unless the artist
  is named too, the title needs two words and half of the query.

After a miss, **Try another search** returns focus to the editable query.
**Search title only** appears for a “title by artist” split with at least
two cleaned words on each side. It starts a new search scored against the
title alone, even if a previous attempt looked up that title and scored it
against the original title and artist. Web search and manual entry stay available.

### Reviewing search misses

Each valid search that finishes with no matches creates one private
`SearchMiss`, including repeats served from cache. A successful fallback,
invalid input, a source outage or a failed selection creates none. The record
is independent of feedback and browser analytics. A database write failure
logs a warning and leaves manual entry available.

```sh
bin/rails search_misses:report       # rank queries in the newest 500 misses
bin/rails search_misses:list         # newest 50 misses as JSON Lines
LIMIT=200 bin/rails search_misses:list
```

In production, use `bin/kamal search-misses` and `bin/kamal search-miss-list`.
The report groups case and spacing variants and counts every submission.
The wording breakdown checks for a title/artist separator, then groups other
queries by the number of terms after cleanup. A separator can be part of a
title, as in “Stand by Me”.

Use the individual records to see the submitted wording, when it missed,
elapsed milliseconds, each keyword or field search and its printable candidate
count. `no_terms` means cleanup left nothing to search. `no_candidates`
means no attempt returned printable rows. For `rejected`, check whether the
matching rules excluded a plausible song. `deadline_reached` means the time
budget prevented another attempt. Attempts include cache hits and exclude
internal HTTP retries.

The report separates searches with candidates on the first attempt from
those with candidates only on later attempts. It counts each rejection reason
once per search. A search can appear under several reasons. Older records
without diagnostics are listed separately. The individual attempts contain
candidate counts by reason in `rejections`, with no candidate metadata.

| Reason | Why the matcher declined the candidate |
| --- | --- |
| `insufficient_terms` | A single term carried no matching signal. |
| `ordered_title` | A query made of common words, single digits or words such as "song" needed an exact ordered title. |
| `required_term` | A required number or corrected compound was missing. |
| `no_overlap` | No significant term matched the title or artist. |
| `short_typo` | Other terms matched and the only unmatched word was one edit from a short word under the spelling rules. |
| `one_term_short` | Some terms matched and the score fell one term below the acceptance threshold. |
| `partial_overlap` | Some terms matched but the score fell further below the threshold. |

These describe matching evidence. A near match can still be a different song.

The record includes whether the visitor was adding to a songbook and how
many sheets the visit had made. It has no account, session, IP or page
identifier. Common links and email addresses are redacted, and their search
variants omitted. Treat reports as private because visitors can type anything
in the search box. The miss record stays out of Umami and the spelling index.

## Songbooks

A generated page can be extended into a songbook: an ordered, token-addressed set
of lyric sheets that prints as one job. A songbook keeps the generated-page
contract — unlisted link, no account, and excluded from indexing.

Select **Edit list** to move a song up or down or confirm its removal. Moves
save immediately and keep the song’s layout. **Done** closes the list controls.
Select a title to preview a song. Change its size or columns in the right
sidebar on desktop or the bottom bar on a phone. **All songs** returns to
the whole-book settings.

**Auto** is the default under **Columns**. It uses two columns only
when that saves a page at the selected text size. Select **One** or **Two**
to override it for this sheet. Your browser remembers the text size across
sheets, but each new sheet starts on **Auto**.

New songbooks start with the sheet’s settings. Each added song inherits
the previous song’s settings. Songbooks save each song’s choice, so even
when the whole book uses Auto, each song can use a different column count.

### Songbook upgrades

Checkout is off by default. Books made while it is off keep their 25-song
allowance. When enabled, new books get 10 free songs. Starting at two songs,
the buyer can upgrade that book for **$6.99 USD once** through Stripe Checkout.
The existing link gains space for 100 songs, numbered pages, an automatic table
of contents and QR-free output. Use the browser’s Print → Save as PDF to keep a
copy. Anyone with the link can edit the book. No account is required.

#### Enable checkout

1. Choose a [Stripe sandbox](https://docs.stripe.com/sandboxes/dashboard/manage)
   for PrintLyrics. Use its test API key with permission to create and retrieve
   Checkout Sessions. The app sets the USD price inline.
2. Run a [local listener](https://docs.stripe.com/cli/listen) authenticated to
   that sandbox. Forward `checkout.session.completed` and
   `checkout.session.async_payment_succeeded` to `/stripe/webhook` on the
   development server. Set `STRIPE_SECRET_KEY`, the listener’s
   `STRIPE_WEBHOOK_SECRET`, and `SONGBOOK_CHECKOUT_ENABLED=true` in the
   development environment. Keep keys out of source control.
3. Test cancel, completing a sandbox checkout from a book, closing the tab
   after paying, reopening the original link and adding song 11. Confirm that
   a book created before activation still allows 25 songs.
4. Deploy the app and migration with sales off. In live mode create a Stripe
   snapshot webhook at `https://printlyrics.app/stripe/webhook` for the same
   events. Follow [Stripe’s fulfillment guide](https://docs.stripe.com/checkout/fulfillment).
5. In the GitHub environment `printlyrics-prod`, set **secrets**
   `STRIPE_SECRET_KEY` and `STRIPE_WEBHOOK_SECRET` to the live API key and
   the live endpoint's own signing secret. Set the environment **variable**
   `SONGBOOK_CHECKOUT_ENABLED` to `true` when ready, then deploy. Kamal passes
   the keys to the web container as secrets. Rails encrypted credentials
   (`stripe.secret_key`, `stripe.webhook_secret`, `stripe.songbooks_enabled`)
   remain the fallback when the corresponding settings are absent.
6. To pause new sales, set the variable to `false` and redeploy. Keep the
   webhook configured to finish payments in progress. Existing allowances
   and paid books survive a pause.

The server reserves one checkout per book. The original browser can resume it
until Stripe marks it expired. A signed notification or a server-side lookup
after the return verifies the matching session, reference, mode, paid status,
amount and currency before granting access. Checkout uses an opaque reference
and never sends lyrics, song titles or book tokens to Stripe. Refunds and
disputes require manual review. They do not automatically remove songs or
revoke a purchase.

Count confirmed upgrades by original allowance without exposing payment IDs.
Umami's `Songbook Upgraded` misses buyers who close the tab, so use this for sales.
See [measuring songbook upgrades](docs/organic-search-operations.md#measure-songbook-upgrades)
for the related Umami events.

```sh
bin/rails runner 'p SongbookPurchase.where.not(paid_at: nil).joins(:songbook).group("songbooks.free_song_limit").count'
```

### Pasted setlists

`/setlists/new` turns a list of 2 to 100 songs, one per line, into one songbook.
The browser asks the server to look up one line at a time, and the server runs
one setlist lookup at a time across all visitors, so a list never floods LRCLIB
or takes every web thread. A line that names its artist is matched outright. A
title that several artists share is marked **Check this**. A visitor can choose
another match, search with different words, paste lyrics, or leave a line out.

The first songs fill a free book and the rest wait on the setlist with their
lyrics loaded. The upgrade offer then counts those songs. Payment confirmation
adds them from the database, even if the buyer has closed the tab. If that step
fails, the paid book shows a free button that adds them.

The entry point is on in development and off in production. To launch it, set
the environment **variable** `SETLISTS_ENABLED` to `true` in `printlyrics-prod`
and deploy. Turning it off hides the form; existing setlists keep working.

Count lists, matches, books and paid upgrades without song or buyer details:

```sh
bin/rails setlists:report          # the last 30 days; DAYS=7 changes the window
bin/kamal setlists                 # the same report in production
```

## Accounts

Accounts are optional, and the tool stays usable signed out. Google is the first
and primary sign-in control on both account pages; email and password are the
fallback. A free account keeps up to ten saved pages in `/library`, counting
lyric sheets and songbooks together. Saved pages stop expiring while they are in
the library. Removing the last save restores the 180-day window unless an
upgrade still keeps the page.

Google creates an account when its verified address is not already in use. It
does not claim an existing email account: without an email-verification step,
that would let whoever registered the address first keep a password to an
account another person later signs into. Existing email accounts sign in with
their password.

Google sign-in is configured with `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_SECRET`, or the equivalent `google.client_id` and
`google.client_secret` entries in encrypted credentials. Register
`/auth/google_oauth2/callback` as the authorized redirect URI — for production,
`https://printlyrics.app/auth/google_oauth2/callback`. Without both values the
Google control is not rendered and the request phase is refused, so the site
never implies a sign-in it cannot finish. Password reset mail uses
`noreply@printlyrics.app` and needs an SMTP provider configured for the
deployment.

## Retention

Free, unsaved pages and songbooks expire 180 days after their last visit. Visits
renew the retention window. Visiting a songbook renews it and every song in it.
An upgraded book and every song still in it have no expiry. A page saved to
an account is kept while the account holds it. A setlist that never became a
book is deleted after 30 days; otherwise it is deleted with its book. Search misses are eligible
for deletion 180 days after submission. Run the task below to purge expired
rows, or use `bin/kamal purge` in production.

```sh
bin/rails lyrics:purge_expired
```

## User feedback

Visitors can describe what they were printing and what got in the way, from the
prompt under a search that found nothing, from the line under a sheet they just
generated, or from the `/feedback` page. Submissions are stored in the
`feedbacks` table and read with:

```sh
bin/rails feedback:demand   # the songs asked for, most requested first
bin/rails feedback:list     # newest first, 50 by default
LIMIT=200 bin/rails feedback:list
```

`feedback:demand` is where a review starts: the same title typed twice counts as
one request, and each row carries its surface, whether it came with a note, and
when it was last asked for. Every row also carries the answer the visitor chose
(`reason`, from `Feedback::REASONS`) and how many sheets the visit had already
made (`visit_sheet_count`) — a request with no sheet behind it is a visitor who
left empty-handed. The `kamal feedback` and `kamal feedback-demand` aliases run
those two tasks against the deployed container, which is where production
submissions are read.

A stored submission is also reported to the site's own analytics service as
`Feedback Submitted`, carrying the song query, the note, the surface it came
from, and the answer, so the demand can be read beside the counts around it.
That report stays on the site's own Umami service, and the reply address is not
part of it. The [measurement contract](docs/measurement-contract.md) owns the
rule and the event's properties.

The form is gated by Cloudflare Turnstile. The site key and the accepted
hostnames are public and live in `config/deploy.yml`; the widget secret is a
credential, with the rest of this project's secrets:

```sh
TURNSTILE_SITE_KEY=...      # config/deploy.yml, public
TURNSTILE_HOSTNAMES=...     # config/deploy.yml, public; never localhost in production
bin/rails credentials:edit  # turnstile.secret_key, unlocked by RAILS_MASTER_KEY
```

A submission is stored only when Cloudflare confirms the token for the
`feedback` action on one of `TURNSTILE_HOSTNAMES`. A declined token, a token
minted for another surface or host, an unreachable siteverify, or a host missing
any of these values is refused: an unjudged challenge is not a pass, so the form
stays closed until the deployment is configured.

Cloudflare's test keys cannot satisfy those checks: their reply carries no
`action` and reports `hostname: "example.com"`, so a test-key submission is
refused. To exercise the happy path locally, add `localhost` and `127.0.0.1` to
the widget's domains in the Cloudflare dashboard and run with the real sitekey
and `TURNSTILE_HOSTNAMES=localhost,127.0.0.1`.

## Deployment

The Dockerfile builds assets without Node.js. Kamal deploys one web container
to the existing Hetzner host, with SQLite stored on a persistent Docker volume.
Deployments require:

```sh
RAILS_MASTER_KEY=...
KAMAL_REGISTRY_PASSWORD=...
```

Analytics runs beside that container as two Kamal accessories — Umami and its
PostgreSQL database. A deploy neither starts, stops, nor updates them; booting
them for the first time needs two more secrets:

```sh
UMAMI_DB_PASSWORD=...   # openssl rand -hex 24
UMAMI_APP_SECRET=...    # openssl rand -hex 32
```

An ordinary deploy does not need those two, and the runbook linked under
Operations owns the setup.

Optional accounts add no required deployment value: without `GOOGLE_CLIENT_ID`
and `GOOGLE_CLIENT_SECRET` (or their credential equivalents), Google sign-in is
hidden and email accounts remain usable. Password reset delivery is the one
account feature that needs a working SMTP configuration; the registration and
sign-in forms do not send mail.

Production sets `DONATION_URL` to the public Ko-fi page in
[`config/deploy.yml`](config/deploy.yml). For local development, set
`DONATION_URL` in the Rails process environment. Rails can also read
`donations.url` from encrypted credentials when the environment variable is
unset. The Support PrintLyrics button appears when a full HTTPS URL is configured.

The `printlyrics-prod` GitHub environment also requires `KAMAL_SSH_KEY`.
CI runs for pull requests and pushes to `main`. Release Please maintains a
release pull request and updates `version.txt`; merging that pull request
creates the release and deploys that commit to production in the same workflow.
The application shows that version in its footer.

## Operations

Errors reach Honeybadger through the `honeybadger` gem. `config/honeybadger.yml`
reads `honeybadger_api_key` from Rails credentials, enables Insights, and keeps
development and test out of the stream, so deploying needs nothing beyond
`RAILS_MASTER_KEY`. Source failures that become visitor copy — a search or
lyrics lookup that stays unavailable after its retries — are reported with the
endpoint, HTTP status, attempt count, and LRCLIB's own explanation. A source
that is busy, rate limiting, or unreachable is an outage it owns, so that
failure reaches Insights as an `lrclib_source_failure` event and opens no
fault; a failure the client did not anticipate, such as an unreadable payload,
is still reported as a handled error. The visitor's query is never included.

Use the [organic search operations runbook](docs/organic-search-operations.md)
to configure Search Console, boot and operate the self-hosted Umami analytics
service and its MCP endpoint, record launch baselines, and run the 30- and
90-day reviews. The
[measurement contract](docs/measurement-contract.md) holds the event vocabulary,
how a surface reports an event, and what must never reach analytics.
