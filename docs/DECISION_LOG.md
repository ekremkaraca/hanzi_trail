# Decision Log

Append-only build & audit history. Cite sections as `§N` in code
comments or commit messages where relevant. Commit hashes are on `main`.

## 1. Full-codebase audit (Rails MVP)

A static + runtime audit (rubocop/brakeman/zeitwerk, test suite, live
browser drive of every page) produced a findings report; each fix below
is one signed commit. Highlights:

- **§1.1 Dead-code resurrection** — commit `42dbd75` had re-added files
  earlier cleanups deleted, including a second `Review::FilterParams`
  under `lib/` that Zeitwerk resolved *instead of* the app/services one.
  Purged: `4186a86`.
- **§1.2 Dead paths** — `review_scope`, `Queue#empty_state_message`,
  unused CharacterEntries queries, helper methods superseded by
  components: `e7e4642`, `07b4ebc`, `e65c6a7`.
- **§1.3 Behaviour fixes** — reset_session leaking into the stored
  return path `db480f8`; UTC day boundaries for streak/velocity (app
  zone now Europe/Istanbul) `440bb06`; GET-with-side-effect session
  reset moved to `PATCH /review/reset` `4b9f9e5`; keyboard Space
  hijacking focused controls `ea14b67`; flash dismissal without
  animationend `f01d24f`; seeds no longer rebuild every join row
  `d7eae53`.

## 2. Live-pass regression + a11y

- The Space guard (`ea14b67`) over-corrected: including `BUTTON` killed
  1–4 rating keys after clicking "Show answer" with the mouse. Caught
  by the browser pass, fixed by splitting guards per key class
  (Space yields to any control; digits yield only to text entry):
  `cb0e915`.
- Alpine `:aria-expanded="aria_expanded"` evaluated a Ruby helper name
  as a JS expression — every collapsible threw and never set the
  attribute. Bound to the real state: `c560836`. Tab↔panel ARIA ids
  wired: `dcc1c74`.

## 3. Pico + Sass → Pure CSS

Rationale: Pico's classless styling caused specificity collisions (the
mobile hamburger was invisible because Pico's `[type="button"]` padding
tied with `.hanzi-nav-toggle` and won on order), the SCSS pipeline could
render the app silently unstyled when `builds/` was empty, and three
dialects (Pico defaults, Bulma-legacy shims, custom classes) coexisted.

- Pipeline swap, look preserved: `c014e47` (vendored Pure v3.1, one
  hand-written `application.css`, dartsass removed).
- Bulma/Pico vocabulary purge: `40095b8`.
- Mobile nav disclosure decoupled from desktop visibility: `ba63add`.
- pure-table/pure-form adopted behind a dark-theme bridge: `42e4eb3`.
- Semantic rating colours (red/amber/blue/green): `938c81a`.

## 4. Ruby 4.0.7 pin + image proof

`.ruby-version`, lockfile and the Dockerfile's `ARG RUBY_VERSION`
synced; verified with a full podman build (ruby 4.0.7, Rails 8.1.4,
assets precompiled): `de72e6d`.

## 5. Content Security Policy

- Enforced same-origin CSP with per-request nonces: `589ed98`.
- Prod 500-console bug found via user screenshots: Turbo's progress-bar
  `<style>` was blocked because the stock `session.id` nonce generator
  yields "" for visitors without a session, and `style-src` was missing
  from the nonce directives. Fixed with `SecureRandom` nonces +
  directive list: `12d5bad`. Brand favicon added (same screenshot
  showed the /favicon.ico 404): `a11d234`.

## 6. Authentication + authorization

- Rails 8 generated authn, password-reset mailer trimmed (no SMTP yet),
  rate-limited login, CLI-only provisioning; `WriteProtection` deleted;
  fail-closed `require_authentication except:` gates: `e70dcdf`.
- action_policy layer: nil-tolerant context, `manage?` default rule,
  explicit public reads, `authorize!` + `rescue_from` mapping,
  `allowed_to?` UI. Two non-obvious traps documented in code: the gem's
  `index?/create?` false stubs, and `allow_unauthenticated_access`
  skipping session resume (fixed with an unconditional resume
  before_action): `18f1855`.
- Character-entry curation (edit pinyin/meaning/radical/notes; delete
  unlinks, never destroys cards) + `after_save` relink on character
  change: `c991e28`. Collateral test deletion restored: `84517ad`.
- **Prod incident:** login 500ed — the rate limiter was the first
  production write to Rails.cache and `solid_cache_entries` never
  existed: `db:prepare` only migrates the primary and
  `db:schema:load:cache` is production-protected. Idempotent
  `db:prepare_solid` added to the release command; incident diagnosed
  live via `fly logs` stack + `PG::UndefinedTable`: `176e3bc`.

## 7. Curator form redesign

Screenshot review of `/flashcards/new`: naked form, 200px default
inputs, counters stranded at the container edge, labels nested in
labels. Card wrapper + Core/Memory-aids sections, `.field` primitive,
full-width stacked controls, brand focus ring on autofocus: `4095de4`.

## 8. Caddy dev TLS proxy

Dev parity for force_ssl/Secure cookies/HSTS (pattern borrowed from the
rg_mvp decision log §21): `Caddyfile` (tls internal on
`https://hanzitrail.localhost:8443`, no :80 bind), `proxy` process in
Procfile.dev, mailer URLs at the proxy origin, `assume_ssl` off in dev.
Verified: HTTP/2 + zstd through the proxy, login `Location` renders as
absolute `https://hanzitrail.localhost:8443/…` proving `request.ssl?`,
direct :3000 unaffected: `6dd2370`.

## 9. Guard CharacterEntry deletion against live card usage

Flashcards#destroy pruned its join rows but never touched CharacterEntry
rows, so destroying cards with unique hanzi silently orphaned them; on dev
data, one character ("审") had already drifted this way across ~90 destroy
cycles (probed: deleting two-hanzi cards repeatedly grew orphans from 0 to
1). Fix: `deletable?` checks every card referencing the entry before
deleting; the controller rejects the attempt with a flash error. Verified
by confirming that trying to delete a referenced entry yields a flash message,
and that deleting truly unreferenced entries proceeds normally. Commit:
`798486b`.

## 10. Stringify non-String query params on public endpoints

ActionController::Parameters coerces everything to strings before filtering.
On `/flashcards` and `/reviews/new` the raw Rails request params were
read directly — a numeric page param (`?page=1`) yielded an implicit cast
through `to_s` inside `select`/`pluck` queries which worked locally but
caused unhandled type-mismatch errors on some adapters; more critically,
non-string params bypassed the intended blank-checks (`present?`) in scope
filters, producing empty-result sets instead of falling through to "show
all". Fix: explicit `.to_s` coercion at the top of both controllers so
every param is a string before any filter evaluation. Proved RED by
reverting: `bin/rails test test/controllers/flashcards_controller_test.rb
-n "/numeric/"` fails until the stringification is restored. Commit:
`c971e02`.

## 11. Validate User email on create rather than relying on PostgreSQL

PostgreSQL's `check constraint` / domain type on `user_emails.email` caught
invalid emails and raised `PG::InvalidTextRepresentation`, returning a 500
error on the login form submission. The user sees a server error screen
instead of a validation message. Fix: `validates :email_address,
format: { ... }` in `User` model with proper locale error messages. This
gives the user a flash-friendly error and stops the DB-level exception
from bubbling up. Proved RED by reverting: submitting malformed email
via the login form raises `PG::InvalidTextRepresentation` → 500. Commit:
`99298e8`.

## 12. Remove dead `dartsass:watch` rake task

The `lib/tasks/dartsass.rake` contained a persistent `sass --watch` loop
that started during development and ran forever unless manually killed. It
was a leftover from a Sass-based theme experiment abandoned months ago; no
Sass files exist in the project anymore. Left running, it occupied a
background thread and muddied Procfile.dev process counts. Delete the file
and verify that `rake -T` no longer lists `dartsass:watch`. Commit:
`8bdd95c`.

## 13. Escape review filter values in session storage keys

Review filters (`source`, `story_status`, etc.) are written into the Rack
session under keys like `"review.filter:source:bilingual"`. Without URL
encoding, a filter value containing "/" or "?" produces a corrupt session
key; subsequent reads return nil (session cookie parsing splits on "/"),
so all filters become invisible — users see every card regardless of their
selection. Fix: `URI.encode_www_form_component` around filter values in
both the set and get paths. Proved RED by reverting: setting `source=bilingual
+&story_status=missing?test` causes all filters to drop silently; restore
the encoding and filters work again. Commit: `ca2bfae`.

## 14. Prune orphaned CharacterEntry rows on card destroy

The destroy path removed flashcard_characters join rows but left the actual
CharacterEntry rows behind whenever no other card used that hanzi. Each
delete cycle of a multi-card collection accumulated orphans (on dev data,
one character had already drifted). Fix: `after_destroy` callback derived
from the card's own `character` list prunes entries that now have zero
remaining links. Does not depend on dependent callbacks ordering since the
character list is derived from the card's persisted data. Regression tests:
destroying a card solely owning two entries drops both; destroying a card
sharing "国" with another keeps "国" and drops only the unshared ones.
Commit: `6807681`.

## 15. Align enum-backed filter behavior for unknown values

Probed on `/flashcards`: `?source=BOGUS` returned 0 rows while
`?story_status=BOGUS` returned all 192 — two different behaviors for the
same class of junk input. Story status is whitelisted; source filtered via
raw `where`, so an unknown value produced an impossible filter. Fix:
`by_source` now ignores values outside `Flashcard::SOURCES` and returns
the unfiltered relation, matching the story_status contract. HSK level and
category stay literal (they're open-ended data; an unimported level
legitimately returns no cards). A regression test boots the production
config in a subprocess and asserts real host allowed / hostile host blocked
under the host-authorization fix (commit 17). Commit: `f12a9b6`.

## 16. Clarify README testing claim

README v1 stated "Comprehensive unit, functional, and system integration
suite." There is no `test/system` directory and CI skips browser tests.
The suite is 259 unit, functional, controller, and ViewComponent tests
running headlessly. Updated the bullet to match reality and prevent
misleading future contributors about what actually runs in CI. Commit:
`94a8327`.

## 17. Pin production Host header allow-list

`config.hosts = []` in production does NOT block anything — ActionDispatch::
HostAuthorization short-circuits and allows every host when its permissions
list is empty (probed: `hosts=[]` passed `evil.example.com` through with
HTTP 200). Production is single-host on Fly. Fix: explicitly add
`hanzitrail.fly.dev` (overridable with `APP_HOST`), keep `/up` excluded
for health checks. Booted the actual production config in a subprocess
(no DB required) and verified: `Permissions#allows?("hanzitrail.fly.dev")`
= true, hostile host = false, middleware returns 200 for real host and
403 for hostile, `/up` exempt on both. A dedicated test bootstraps the
production environment in a child `rails runner` process to catch reverts
in CI. Commit: `9ae4bfa`.

## 18. Remove orphaned PWA views

`app/views/pwa/manifest.json.erb` and `service-worker.js` existed with no
route rendering them and no `<link rel="manifest">` in the layout. Both
paths returned 404 — dead code implying a feature the app does not ship.
Delete the views and correct the CSP comment that referenced the PWA
manifest. A future PWA effort can re-add routes and manifest linking
together. Commit: `272d26e`.

## 19. Speak button requires a Mandarin voice

The review "Speak" button set `utterance.lang = "zh-CN"` but left
`utterance.voice` unset, so a browser with no Chinese voice read hanzi
with its default (usually English) voice — the "Chinese letter" effect the
controller's own comment described. The only signal was a console warning
("No Mandarin/Chinese voice found. Using default voice."), so the user
heard a wrong pronunciation and had no idea why.

The warning was also frequently a false negative: `getVoices()` is
asynchronous, the list was read once at connect, and the handler was
assigned as `speechSynthesis.onvoiceschanged` — replacing any other handler
on the shared object and re-binding on every Turbo navigation. Clicking
before the browser populated the list reported "no Chinese voice" on
machines that have one.

Decision: never substitute a non-Chinese voice for hanzi. Voice discovery
moved to `app/javascript/speech/voices.js` and resolves the list
asynchronously (a `voiceschanged` listener plus polling, with a 1s
timeout), so "no voice" now means no voice. The controller tracks
availability as unknown / available / missing: the button stays usable
while unknown (a slow voice list never blocks audio), and on missing it is
disabled with an explanatory title while a hint appears with per-OS steps
to install a Mandarin voice. The Speak action re-checks the live list at
click time, since voices can finish loading after the page rendered.

Verified in a live browser: with no voices the Speak button renders
disabled and the hint visible; with a zh-CN voice present the button
re-enables and the hint disappears; no console or page errors. Commit:
`83bf999`.

## 20. Supply character-entry pinyin from a dictionary

CharacterEntry carried a pinyin column that nothing ever filled. The
linker derives entries from a card's character string and leaves the
reading blank, so 235 of the 236 entries rendered "Pinyin not added
yet" and only a curator typing each one could change that.

Candidate sources were compared against the real data rather than on
reputation. The `pinyin` gem (last released 2009) and `chinese_pinyin`
were rejected — the latter's own README shows `广州 → "yan zhou"`, and
its polyphone handling needs a manual `Words.dat` override. `pinyin-pro`
(JS) is the most accurate library but the app has no node toolchain and
a 950 KB client bundle is the wrong shape for a server-side backfill.
Unihan is authoritative but multi-file; `mozillazg/pinyin-data` already
merges it into one plain-text file, `U+4E00: yī  # 一`, MIT licensed and
actively maintained.

Chosen: `pinyin-data`'s `pinyin.txt`. It covers 235 of the 235 missing
entries — every one — which removes the need for a syllable segmenter
or any positional guesswork. Cross-checking it against the curated card
pinyin gives independent confidence: 83 of 86 single-character cards
match a dictionary reading exactly, and of 209 per-character readings
across the multi-character cards, 205 match the dictionary's primary
reading, 4 match an alternative, and 0 conflict. The three outliers
are our own card-data bugs (`电=diànhuà`, `鑫=xīnmiǎo`, and `喂=wéi`,
an interjection reading the dictionary does not list).

Two decisions shape the storage. Readings are stored comma-separated
with the primary first (`cháng,zhǎng`) — 119 of the 235 entries are
polyphonic, so a single value would lose the alternatives; the entry
page renders the primary with the alternates as a secondary note, and
the card page shows only the primary. Provenance is tracked in a new
`pinyin_source` column (`manual` / `dictionary`): the importer fills
blanks only, `FORCE=1` re-imports only values a previous dictionary run
wrote, and a curator editing the pinyin marks it manual — so curated
values and entries of unknown provenance are never overwritten.

Ships as `bin/rails character_entries:fill_pinyin[path/to/pinyin.txt]`,
following the HSK importer's import-by-path workflow, with `DRY_RUN=1`
to preview. Commits: `cd8c196` (import), `c17859c` (display).

## 21. Repair the card data the pinyin findings exposed

The dictionary cross-check in §20 flagged three cards. Digging into all
41 cards whose pinyin begins with a capital letter turned one defect
into four, split cleanly by the card's source field.

The imported twelve were wrong twice over. `complete-hsk-vocabulary`
marks proper nouns with a capitalized pinyin and lists the headword
sense first, so `forms.first` imports a surname or abbreviation: the
first form of 书 is "Shū" / "abbr. for 书经", with the word the app
teaches ("shū", "book") in a later form. The capitalisation was the
visible symptom of the wrong sense. The thirty curated cards starting
with a capital are correct and stay: 中国, 北京 and friends are proper
nouns, the dataset capitalises them, and the upstream entry has a
single form.

The importer now prefers the first form whose pinyin is fully
lowercase — the dataset's own marker for a common sense — with one
explicit preference for 那, where the first lowercase form is still the
wrong reading. Since the importer never rewrites an existing card,
`HskReimporter` re-derives `source=hsk` cards from the same file, and
repairs a card only when both values still equal what the old rule
wrote: Flashcard has no provenance column, so "matches the known past
import" is the only line separating curated edits from bad imports.
Eleven cards changed, 137 were already correct, none were edited by a
curator, and 汉语 keeps its capitalised headword because its entry has
only that form.

Two curated data bugs needed no disassembly: the 电 card held
"diànhuà" and "telephone" — 电话's reading and gloss — while separate
cards covered 电脑, 电视 and 电影, so the character field was the wrong
part and the card became 电话 through the model, keeping the entry
relink that gives 话 an entry and 电 to the four cards that still read
it. 鑫 lost the two-syllable typo "xīnmiǎo" to "xīn". Both repairs are
conditional migrations, so a card a curator fixed first keeps its.

The remaining 40 spacing mismatches were a data bug in the other
direction — curated multi-character cards have no syllable separator,
imported cards do, so a learner saw two conventions. Fixing them needs
a syllable segmentation, which the dictionary supplies: `segment`
splits a toned transcript one syllable per character, tone-marked
candidates must split on real tonic readings (a base-form comparison
would call "Xīān" the syllable 先 xiān) and the character count
disambiguates where greedy matching misfires ("Háng" + "uó" before
"Hán" + "guó"). The audit is report-only elsewhere: it uses the
dictionary to say which readings are simply wrong, which differ in
tone, and which are the neutral tones the dictionary writes with a
mark — and it does not rewrite any of those, because a card may hold a
reading the dictionary omits (喂 "wéi").

Commits: `aeb0d96` (common sense), `3d9e087` (`hsk:reimport`),
`60dff07` (dry run), `fef2c80` (电/鑫), `d6cbc51` (audit + spacing).

## 22. Let pinyin tasks fetch their source when no path is given

§21's repairs all import a source file by path: the handwritten
workflow was download, then run, which is obvious on a laptop and
impossible on a deployed machine that has no shared disk — the first
production run aborted with `Pinyin dictionary not found: pinyin.txt`.

Three ways out were compared. Vendoring the two source files into the
repo (985 KB of `pinyin.txt`, 9.8 MB of `complete.json`) makes every
task runnable anywhere with zero argument, and dictionary bumps become
reviewed diffs. Copying the files onto the fly machine keeps zero code
changes but is manual per environment and evaporates on the next image
deploy. Fetching at run time introduces network into a mutating tool.

Chosen: fetch at run time with Faraday (the user added the gem), when
the task is run without a path — `SourceFetcher.open` hands the block
either the fetched tempfile or a plain path it was handed, which keeps
the "download and point at it" workflow working locally and makes the
no-argument form the one production needs. The tempfile is produced
inside the run and deleted after the block, so runs leave no bytes
behind; HTTP-status and connection failures raise with the URL so a
console run names what it tried to read.

The remaining drift risk is upstream changing under a run's feet; the
sources are versioned upstream and the audit is read-only, so the one
mutating task (fill_pinyin) only ever fills blanks. If drift ever
becomes observable, pinning a released tag or vendoring a copy remains
the smaller change left open rather than the default.

Ships as: every pinyin task now runs bare
(`character_entries:fill_pinyin`, `hsk:reimport`,
`flashcards:audit_pinyin`) with the optional path argument unchanged.
Commits: `70eb96f` (fetcher), this one (docs).

## 23. One log line per request in production

Production log browsing was a snapshot of fly's prefixed stream saved
into `tmp/`, and reading it was slow for reasons visible in any single
request: four to six lines per request, each repeating ~60 characters
of prefix (timestamp, machine, region, level, request id), the
timestamp written twice, and the one line carrying status and duration
— "Completed 200 OK in 233ms" — omitting the path, so answering "which
requests were slow or failed" needed multi-line regex. Health-check
lines, Solid Queue chatter and the ActiveStorage warning about a
missing `image_processing` gem (nothing attaches files anywhere in
`app/`) shared the same stream.

Three directions were compared. Slimming Rails' default format with a
hand-written formatter reimplements what lograge already maintains.
Structured JSON inside the app optimizes for machines, while `fly
logs -j` already delivers every line as JSON with `level`, `message`
and `timestamp` when a machine-readable view is wanted. Keeping the
default left the four-lines-per-request problem unsolved.

Chosen: lograge — in production first, widened to every environment
once the format proved out. One `method=… path=…
status=… duration=…` line per request keeps the request-id tag, so a
request is still one `grep` while a whole incident becomes one
`grep -v status=200`. The parts lograge drops are added back on purpose:
its query-string stripping removes the search text, so a whitelisted
`query` param comes back; and `user` (from `Current.user`) is appended,
because an error line without an account is an error nobody can
reproduce. `/up` is ignored explicitly - `silence_healthcheck_path`
stopped covering it once Rails' request subscriber was detached.
Exceptions keep their status and `error="…"` in the line with the
backtrace still logged by the exceptions middleware, and development
keeps its debug-level SQL underneath the request line in
log/development.log, which is what still makes that file worth reading
for query work.

Verified by booting in production mode and publishing a synthetic
`process_action` event, since production config cannot run under the
test environment, and by driving a real development request through
Puma once the config moved to an initializer. The ActiveStorage warning
went with it.

Commits: `d9853a3` (lograge), `bb4067f` (variant processor),
`a301adb` (all environments), this one (docs).

## 24. Act on the external audit of 2026-10-23

An outside audit (`tmp/audit_261023_ling31flash.txt`) re-examined the
app and its claims were re-run against this checkout before anything
was changed: brakeman reports 0 warnings with exactly one entry in
`config/brakeman.ignore`, bundle-audit reports no vulnerabilities, and
the suite is green — its "323 tests" reconciled once the phone and
voice fixes from the previous night were accounted for, since the run
that said 318 here predated them. Its clean list matched this repo's
own phase-1 findings line by line.

Two of its suggestions were taken. Review writes get a rate limit:
`preferences` and `reset` only touch the caller's own session and need
none, but `update` mutates shared card state under a lock and appends a
ReviewAttempt row, and `rate_limit` existed only on sign-in. 60 per
minute sits far above human review pace so a session cannot trip it,
while every scripted row now has a budget. Rails skips limiting when
the store's increment returns nil, which is what lets the test
environment's null store keep every other controller test untouched;
the tests swap increment on that store and restore it with `ensure`.
The flashcard index gets a page cap: `current_page` bounded the bottom
but not the top, so `?page=999999999` made PostgreSQL walk the offset
before returning nothing, and `MAX_PAGE` now clamps beside the existing
lower bound.

Three suggestions were declined on this data. The pg_trgm index on
`flashcards.character` backs only `required_by_cards`, which runs on a
curator's destroy — and the audit passed over `search`, which uses the
identical unindexable pattern on the hot path, which is the clearest
sign that table scale, not the query shape, is the real answer: both
are noise at 194 cards and stay noise at 11,000. The Queue's separate
LIMIT 1 and COUNT save one count over a small filtered relation per
page view. The stats pluck was reported for the second time: the
`DISTINCT ... AT TIME ZONE` pluck grows with distinct calendar days
rather than attempts, as its own comment documents, and was already
deferred once for exactly that reason.

Commits: `753a805` (rate limit), `b9723cf` (page cap), this one
(docs).

## 25. Act on the follow-up audit of 2026-10-23 (Pi round)

A second outside audit re-ran the tooling (326 tests green, brakeman 0
with one ignored entry, bundle-audit clean, rubocop Security,Lint clean)
and matched this repo's own §24 findings on the security side - no open
redirects, mass assignment, CSRF/CORS gaps - then went after scheduling,
scaling and consistency. Every claim was again checked against the
checkout before anything changed. One finding was wrong as stated:
`Flashcard#last_reviewed_at` was reported as unused; it is the show
page's "Last reviewed" line. It is fine where it lives, so it got a
guard-rail comment (`6afdd90`) instead of a rewrite.

Eight commits, one per fix:

- `db0da91` scheduled the session purge. The rake task existed but
  nothing ran it while the auth concern's comment claimed it did - so
  expired rows, each with an IP and user agent, accumulated forever.
  `purge_expired_sessions` now runs daily on solid_queue; the rake task
  stays for operators. The backlog's "Session sweep" item retired.
- `60bd009` added REQUIRE_AUTH_FOR_REVIEWS, the escape hatch §24's
  rate limit implied but never shipped. Anonymous practice stays the
  default; the flag makes the one shared-state write endpoint
  sign-in-only, checked per request so a fly secret flip is enough.
  The gate runs ahead of the limiter - a bounced flood costs zero
  writes and zero limiter budget.
- `0357c1d` bounded the day-bucketing plucks to WINDOW_DAYS = 366,
  reversing §24's second deferral once the fix got cheap: a streak
  longer than its own window is unreachable from inside it, and both
  sides of velocity's ratio move to the window together so the average
  cannot deflate. The boundary is 367 calendar days because
  local-midnight -366 counts whole; tests pin the gap case and the cap.
- `296a261` shipped the pg_trgm indexes §24 declined, but only after a
  probe settled what §24 had assumed. The trigram tokenizer does serve
  CJK on this database (show_trgm of "网络" yields 3 tokens;
  "character" ~~* '%网络%' is an Index Cond on a trgm GIN scan with
  enable_seqscan=off), and at 194 rows the planner correctly still
  seqscans (~20 vs ~2100). The indexes are inert-but-correct today,
  automatic tomorrow, which beats building them under a growing table.
  The probe also cleaned up after itself: dev DB back to plpgsql only,
  no stray indexes, before the migration wrote itself.
- `90ff2aa` carried QueryParam.scalar to the render path. Controllers
  had guarded scope inputs since `c971e02`, but the filter bar, the
  index empty state, and the sign-in email echo re-read raw params, so
  ?query[]=a painted the Array's to_s back into a field. No XSS - ERB
  escapes - just the last unguarded corner of the same input story.
- `9a6f798` stopped the refused character destroy from asking the same
  LIKE scan twice (deletable?'s none?, then required_by_cards.count for
  the message). One loaded list answers both; the test now counts LIKE
  scans through the SQL notification and pins the exact alert number,
  verified 2-against-the-old-code, 1-with-it.
- `969c258` cached the stats aggregates as one bundle for a minute -
  the seven day-granularity reads §24 left alone when they were
  unbounded and costlier; measured 11 review_attempts reads per stats
  view down to 4 inside the window. The recent-activity feed stays out
  deliberately: it is the stat that answers "what just happened". The
  suite's NullStore cannot prove a cache, so the test swaps a
  MemoryStore in and restores it, the way the rate-limit tests swap
  increment.
- `aec77fc` merged the queue's LIMIT 1 and separate unbounded COUNT
  into one bounded read of at most 500 ordered rows feeding both
  next_card and remaining_count - §24 declined a narrower version of
  this complaint, and the fix takes both queries out instead of
  trimming one. Below the cap the number stays exact (the whole table
  is 194 cards); above it remaining_count is a documented lower bound.

Two traps the tests hit and recorded rather than worked around: the pg
adapter parameterizes both LIKE values and LIMIT counts, so SQL
notification counters must match the placeholder shape
(`character LIKE $1`) and read bind values, never literal SQL text -
the first draft of each counting test failed honestly before the
matcher learned that.

Full suite: 336 runs, 1016 assertions, 0 failures; coverage stays
~98%.

Commits: the eight above, this one (docs).

## 26. Dockerfile Ruby pin guarded against .ruby-version drift

A FROM tag cannot be derived from file contents, so the Dockerfile has
to restate the Ruby version as an ARG; what can be automated is the
agreement between the two. The guard COPYs .ruby-version into the base
stage and fails the build naming both values whenever they disagree,
which makes .ruby-version the single authority - mise and CI's
setup-ruby already read it, and the ARG default stays so Fly's argless
deploys keep working. Passing --build-arg at every invocation was
rejected (every builder must remember it, and Kamal's own commented
example shows the format trap); a CI grep was rejected as redundant
once the build itself refuses to proceed. The local podman proof was
skipped; the guard expression was verified directly in bash, both
directions (match passes and cleans up, drift exits 1 naming both
values).

Commits: `6ac4036` (guard), this one (docs).

## 27. Collapsible boxes migrate off Alpine (cluster 1 of 5)

The first of the five Alpine clusters inventoried before the work
started. The box now renders its initial state from the server -
aria-expanded on the header, the caret class, the body's hidden
attribute - and a small Stimulus controller keeps the three in step on
toggle. The DOM is the state: no connect hook, no values, and a closed
box is closed before any JavaScript runs, which x-show plus x-cloak
could never promise (there was always a pre-boot window). The dead
Alpine.data("collapsible") registration was removed with it - no
template ever used x-data="collapsible", the box had always rendered an
inline object, and ARCHITECTURE.md had drifted into listing the
registration as live. The [x-cloak] CSS rule stays until the remaining
clusters land. Verified in a real browser on /stats: all five boxes
start closed, a click opens (body shown, aria-expanded=true, caret
rotated) and a second closes, console clean. The component test now
pins the data-collapsible-target attributes because the browser pass
caught a first draft that wired the controller without them - exactly
the failure the old x-data assertion could not have seen.

Commits: `a3adf0b` (migration), `49027f7` (navbar), this one
(docs).

## 28. herb-lint triage and the first two fix waves

bunx @herb-tools/linter (libherb 0.11.1) over the repo reported 33
errors and 11 warnings in 64 files. The triage split three ways.
Twenty-one component templates and views end without a trailing
newline - latent since they were written, surfaced by the linter
rather than by any recent change. Ten html-no-space-in-tag "errors"
are false positives on the minified one-line SVG of Rails' stock
public/ error pages (adjacent self-closing elements need no
separating whitespace; the files are untouched since app init), so
the lint scope belongs on app/, not the repo root. The eleven
warnings are the remaining Alpine surface itself - ten
invalid-in-HTML attribute names (@click, :class, :aria-expanded,
:aria-selected) across the four unmigrated clusters, plus one
aria-label casing nit on the navbar - so herb doubles as a progress
dial for the Alpine removal: the collapsible cluster's warnings are
already gone from this run.

Two findings need real work beyond hygiene. The review tabs'
role="tab" anchor has no href, so keyboard users cannot focus it
(html-anchor-require-href) - deferred to the answer-tabs cluster,
which also owns the redundant double @click on the tab li and its
anchor. And a3adf0b's own template put <%= " hidden" %> in attribute
position, exactly what erb-no-output-in-attribute-position exists to
catch; the control-flow form emits byte-identical HTML with a
statically readable attribute list. herb is not yet in CI (ci.yml
runs brakeman, bundler-audit, rubocop and the suite) and wiring it
before this cleanup would have gone red on all 33 errors.

Commits: `68e0481` (attribute position), `6cdcc14` (newlines), this
one (docs).

## 29. herb-lint closes to zero errors

The three remaining triage items from §28 land. The review tabs'
role="tab" anchors had no href, so keyboard users could not focus
them (html-anchor-require-href) - each anchor now links to the panel
it controls, the id aria-controls already names; the existing
@click.prevent keeps clicks from navigating, and the rest of the tab
markup stays with the answer-tabs cluster. .herb.yml excludes
public/, removing the ten html-no-space-in-tag false positives on
Rails' stock minified-SVG error pages from every invocation, so the
bare command no longer depends on a remembered path scope. CI's lint
job runs herb after rubocop - setup-node, then npx
@herb-tools/linter@0.11.1 --github, pinned to the version this
triage used because the project carries no npm lockfile for it; the
step exits nonzero on errors, and the eleven remaining warnings (the
Alpine attribute syntax) annotate PRs without failing the build.

Commits: `1bfc110` (tab href), `e5447e5` (lint scope), `ad34942`
(CI), this one (docs).

## 30. Navbar moves off Alpine

Second cluster of the five. The nav now uses a Stimulus
navbar controller: it tracks open/closed state on mobile, collapses
a stale open menu when crossing the 600px breakpoint, and closes
on nav link and sign-out clicks. The hamburger shows on mobile
only, its bars animate via a .nav-open class toggled by the
controller, and aria-expanded reflects the real state. CSS media
queries continue to own the layout breakpoint; the links list uses
the hidden attribute (with a [hidden] display:none guard added to
the mobile rules). The dead Alpine.data("mobileNav") registration
was removed, aria-label became sentence case, and the @click
Alpine syntax is gone from the template and helper.

Commits: `49027f7` (migration), this one (docs).

## 31. Review answer tabs move off Alpine

Third cluster of the five. Tabs now use a Stimulus tabs
controller: click handlers live in JS, panels use the hidden
attribute with an initial hidden state on non-default tabs, and
ARIA (aria-selected, tabindex) stays in sync. The template
drops x-data/x-show/@click Alpine directives; a small
erb-output-in-attribute-position fix keeps the hidden attribute
using control-flow ERB. The existing keyboard shortcut gating in
the review Stimulus controller remains unchanged.

Commits: `548d84b` (migration), this one (docs).

## 32. Character counter moves off Alpine

Fourth cluster of the five. A Stimulus char-counter controller
watches the textarea, updates the live count, and toggles a
warning class when at or over the limit; the form component drops
x-data, x-ref, :class and x-text directives. The Alpine.data
registration is removed.

Commits: `2326559` (migration), this one (docs).

## 33. Review answer visibility moves off Alpine

Fifth and final cluster of the five inventoried before the work
started. Answer show/hide moves to the Stimulus review controller:
the toggle button calls review#toggleAnswer, the answer section
uses the hidden attribute and a target, and Space dispatches the
controller action directly. x-data="reviewCard()", x-show/x-cloak
from the answer section, and @click/x-text from the prompt button
are removed; the controller still accepts the legacy
review:visibility-changed event. Alpine is no longer used for
local UI state in the app templates/controllers the migration
touched, and the remaining [x-cloak] CSS rule can be dropped if
no other Alpine surfaces remain.

Commits: `fe8a7cb` (migration), `bff709f` (test), this one (docs).

## 34. Alpine deleted; CSP drops unsafe-eval

With every cluster on Stimulus (§27, §30-§33) the framework itself
is removed: the vendored alpinejs.js copy, its importmap pin, the
import/start bootstrap, the [x-cloak] rule, and stale comments
crediting Alpine with UI state (including ARCHITECTURE.md). The
review:visibility-changed bridge §33 kept as accepted legacy had
zero dispatchers once Alpine's $watch was gone, so its listener
and handler were deleted as dead code instead of remaining a
compat path to nothing.

The CSP's own comment had called 'unsafe-eval' solely Alpine's
(x-data expressions compile through new Function), so
script-src is now just 'self' - the reason the §5 backlog item
said to wait on a template-based CSP build never applies to
deletion, and that backlog item narrows to the still-open report
endpoint. Verified in a real browser under the tightened policy:
root, /stats and /review load with empty console and error logs;
collapsible toggles, the mobile menu opens and closes (media query
plus hidden guard), the answer toggle reveals its tabs, and tab
switching works.

Commits: `c77055a` (removal), `730dbc8` (CSP), this one (docs).

## 35. stimulus-components adoption: auto-submit, character-counter, textarea-autogrow

Three controllers move from hand-rolled to the maintained
stimulus-components collection, chosen for fit rather than novelty.
Vendoring is the adoption mechanism, not CDN pinning: the §5 CSP
pins script-src to 'self', so each controller lands under
vendor/javascript/stimulus-components/ with its MIT header, gets an
explicit importmap pin, and registers in controllers/index.js - the
vendored dir sits outside the eager-load path by design.

auto-submit makes the browse filter bar's three selects (source,
hsk_level, story_status) submit on change with a 150 ms debounce;
text fields deliberately stay manual so typing a query never fires a
request per keystroke. One Rails gotcha cost a full debug cycle:
data: passed inside form.select's options hash is silently dropped -
it must be the fourth (html_options) argument.

character-counter replaces the custom controller §32 built during
the Alpine removal, and fixes a latent correctness bug: the custom
one measured JS .length (UTF-16 code units) while Rails' length
validations count code points, so an astral character like 𠮷 read
5 against the server's 4. The vendored controller supports
countUnit "code-points" - set on every counter field - and maxlength
now mirrors the server cap, which makes the old over-limit warning
state unreachable; the custom controller and its CSS modifier are
deleted with it. Countdown mode is unused: the cap is a maximum, not
a budget.

textarea-autogrow grows the five story-layer textareas and the entry
notes field to fit content; rows stays the minimum height. It
coexists with character-counter on the same element (Stimulus allows
multiple controllers; one reads value, the other sets height), and
CSS resize:none keeps the drag handle from fighting the controller.

Two candidates were evaluated and rejected on evidence: notification
pulls in stimulus-use for its transitions, and the flash controller
already carries two documented fallback fixes; hotkey's guard tests
pointer-events, which does not respect the hidden-attribute gating
that commit `2284958` added before the answer is revealed - adopting it
as written would have resurrected that bug.

Verified in a real browser: selecting HSK navigates without the
Filter button; typing "𠮷网测试" shows 4; eight typed lines grow the
story box 144px to 188px with the counter updating in the same input
event; console clean throughout.

Commits: `2312b66` (auto-submit), `437277f` (README credits),
`a24c99b` (character-counter), `12a55f8` (textarea-autogrow),
this one (docs).

## 36. HSK 2.0 out, HSK 3.0 in: the new-1..new-5 migration

The single old-1 band (150 words) is replaced by the HSK 3.0
exclusive lists for levels 1-5: 506+750+953+972+1059 = 4,240 words
across 1,499 distinct characters. Two dataset facts made the swap
clean: every distinct character of old-1 also appears in new 1-5, so
character_entries (and any curator-typed metadata on them) survive
the card deletion; and the schema is identical across schemes, so
HskImporter parses the new files unchanged. exclusive/ over
inclusive/ so each word carries exactly one hsk_level tag; unminified
JSON over .min to avoid a key-decoder in the importer for ~2 MB.

Deletion precedes import, deliberately: the importer skips persisted
characters, so a surviving old card (爱) would block its new-N
replacement and keep a stale band. Review attempts on old cards
cascade away - accepted explicitly, HSK 3.0 supersedes the band.

Two governors keep a 4,240-word import from becoming a 4,240-card
wall: the importer staggers next_review_at across STAGGER_CYCLE_DAYS
(30) days per level with a one-cycle-per-level offset (new-1 starts
today, new-5 at day 120), and DueFlashcards admits at most
NEW_CARDS_PER_DAY (20) never-reviewed cards per day on top of the
spread - repetitions are never capped. Known leak, commented: a card
rated "again" twice today stops counting as introduced, so the cap
drifts toward MORE practice, the safe direction.

Single-character entries backfill CharacterEntry#radical (the entry
page renders it; HSK characters had none); multi-character entries
are skipped since their radical belongs to the headword only.
Curator values are never overwritten. The HSK filter select now
derives its options from DISTINCT hsk_level with learner labels
("new-3" -> "HSK 3"), so future bands need no template change.

Verified on the dev database: migrate_to_v3 deleted 148 old cards,
imported 4,227 (13 characters already existed as curated cards and
kept their source - the skip policy, unchanged), linked 1,512
characters, backfilled 865 radicals; a re-run deleted 0 and changed
nothing (idempotent); due-today stayed small with the first imported
card due tomorrow. Prod: run bin/rails hsk:migrate_to_v3 once after
deploy, then character_entries:fill_pinyin for the new bare entries.

Commits: `44a9578` (datasets), `8efa704` (stagger+radicals),
`c1603a4` (migration task), `b239a47` (daily cap), `a0326e4`
(derived filter), this one (docs).

## 37. HSK migration preflights its replacement before deleting

Finding 25: migrate_to_v3 destroyed the old HSK 2.0 cards (and their
review_attempts) before checking that the five new-N dataset files were
present and valid. A missing or malformed file - an incomplete download,
a typo'd path - left the deck half-migrated with review history gone and
no way back. The fix validates every replacement file up front
(HskImporter.validate_dataset!) and only then deletes.

Preflight, not an outer transaction, deliberately: HskImporter commits in
100-entry chunks so a killed prod run (ssh drop on Fly) keeps its progress
and a re-run resumes. Wrapping delete+import in one transaction would roll
back every chunk on any failure and defeat that resumability - trading the
data-loss bug for a different one. Preflight removes the realistic failure
(bad or missing dataset) while leaving the chunked, resumable import
intact. The orchestration moved from the rake task into HskMigrator so the
preflight is testable with real files (the repo has no mocking framework);
the task is now a thin wrapper and progress logs via Rails.logger.

Commits: this one.

## 38. Solid bootstrap refuses a partial schema instead of reconciling it

Finding 26: db:prepare_solid guarded each schema dump with one
representative table, but the dumps load with force: :cascade and the
queue dump defines 11 tables. A partial state either skipped (leaving
tables missing) or loaded over existing rows (dropping them).

The guard now reads every table a dump defines - from the dump itself, so
it cannot drift - and loads only when none are present. The deliberate
choice is to ABORT on a partially-present schema, listing present vs
missing, rather than auto-reconcile: force: :cascade makes any load over
existing tables destructive, and silently completing a half-applied
schema could mask a deeper problem (a failed deploy, a manual change).
An operator gets a clear stop and reconciles by hand. The decision lives
in SolidSchemaBootstrap so it is testable with a plain connection double
against the real dumps; the rake task stays a thin wrapper.

Commits: this one.

## 39. Single-learner MVP: global SRS state and anonymous writes accepted

Decision: keep review state global and anonymous practice enabled
(Option 0). The app is a personal tool - the owner is the only learner,
testing on hanzitrail.fly.dev - so one shared deck state is correct, not a
bug. Building per-user infrastructure before there are multiple users
would be premature.

Two concerns are deliberately kept apart: who may write (access control)
and whose progress it is (data model). REQUIRE_AUTH_FOR_REVIEWS gates only
the former; it does not make state per-user. Because the SRS fields
(ease, next_review_at, review_count, success_streak, difficulty) live on
the shared flashcards row, any write - anonymous or signed-in - moves the
one shared schedule.

Residual risk while the URL is public: any visitor can mutate the deck
(no attribution, no undo). The cheap mitigation is flipping
REQUIRE_AUTH_FOR_REVIEWS=1 (already built); it is optional while only the
owner reviews, and is the first lever to pull before inviting others.

Expansion path (deferred, see BACKLOG): when a second real learner needs
independent progress, per-user SRS is a data-model change, not a flag.
The scheduling state must move off flashcards into a per-user join table
(user_card_states), review_attempts gains user_id, and Scheduler, Queue,
StreakCalculator, Stats and the new-card budget all become user-scoped.
Adding user_id to review_attempts alone attributes the log but does not
stop scheduling interference. Plan it as an expand/contract migration
(backfill from the current global state, dual-read, cut over, drop the
SRS columns from flashcards), preserving the existing locking and
time-zone discipline. Trigger: a second learner, or a public launch.

Commits: this one.
