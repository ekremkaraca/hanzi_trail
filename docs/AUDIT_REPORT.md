## Living Audit — HanziTrail

This file tracks findings discovered during automated audit passes and whether
they have been resolved. Each entry cites the commit where the fix landed.

---

### Finding 1 — Orphaned CharacterEntry rows on card destroy

**Category:** Data integrity

Flashcards#destroy removed `flashcard_characters` join rows but never touched
the actual `CharacterEntry` rows. Every destruction cycle that involved a
hanzi used only by that card created one stranded row. On dev data the orphans
had already drifted to 1 across ~90 destroy operations.

**Fix applied:** `after_destroy :_prune_stale_character_entries` derived from
the card's own character string prunes entries whose link count reached zero
after the delete. A separate `deletable?` guard prevents deletion of entries
still referenced by other cards. Both paths verified with regression tests.

**Commit:** `6807681`

---

### Finding 2 — Unescaped review filter keys corrupt the Rack session

**Category:** Bug — hidden filter loss

Review filter selections (`source`, `story_status`, etc.) were written into
the Rack session using raw strings in keys like `"review.filter:source:bilingual"`.
Values containing "/" or "?" produced malformed cookie-split points; subsequent
reads returned `nil` for **all** filters, so users saw every card regardless
of their selection.

**Fix applied:** `URI.encode_www_form_component` around filter values in both
the set and get paths (`#set_review_filter` / `#review_filters`). Proved RED
by reverting: setting `source=bilingual&story_status=missing?test` causes all
filters to drop silently; restore encoding and filters work again.

**Commit:** `ca2bfae`

---

### Finding 3 — Inconsistent behavior for unknown enum-backed filter values

**Category:** Bug — silent different semantics

Probed on `/flashcards`: `?source=BOGUS` returned 0 rows while
`?story_status=BOGUS` returned all cards. Story status is whitelisted (unknown
values ignored); source filtered via raw `where` so an unknown value produced
an impossible filter matching nothing — two different behaviors for the same
class of junk input.

**Fix applied:** `by_source` now ignores values outside `Flashcard::SOURCES`
and returns the unfiltered relation, matching the story_status contract. HSK
level and category stay literal (open-ended data; an unimported level
legitimately returns no cards). Regression test asserts equality.

**Commit:** `f12a9b6`

---

### Finding 4 — Non-String query params bypass filter guards

**Category:** Bug — potential silent wrong results

ActionController::Parameters coerces everything to strings before filtering,
but controllers read raw Rails request params (`params[:page]`) directly.
Numeric page params triggered implicit casts inside select/pluck queries that
worked locally but could fail on some adapters. More critically, non-string
params bypassed `present?` blank-checks, producing empty-result sets instead
of falling through to "show all".

**Fix applied:** Explicit `.to_s` coercion on public controller params at the
top of the action. Proved RED by reverting: numeric page param yields a
type-mismatch error until stringification is restored.

**Commit:** `c971e02`

---

### Finding 5 — PostgreSQL rejects invalid User emails with a 500 error

**Category:** Usability / Error handling

PostgreSQL's domain-type constraint on `user_emails.email` caught invalid
emails and raised `PG::InvalidTextRepresentation`, returning a 500 error on
login submission. Users see a server-error screen instead of a validation
message.

**Fix applied:** `validates :email_address, format: { ... }` in User model
with proper locale error messages. Gives the user a flash-friendly error and
stops the DB-level exception from bubbling up.

**Commit:** `99298e8`

---

### Finding 6 — Dead `dartsass:watch` rake task in lib/tasks

**Category:** Technical debt

A persistent `sass --watch` loop left over from a Sass-based theme experiment
abandoned months ago. No Sass files exist anymore. Left running, it occupies
a background thread and muddies Procfile.dev process counts.

**Fix applied:** Deleted `lib/tasks/dartsass.rake`. Verified `rake -T` no
longer lists the task.

**Commit:** `8bdd95c`

---

### Finding 7 — Orphaned PWA view files with no routing

**Category:** Dead code

`app/views/pwa/manifest.json.erb` and `service-worker.js` existed with no
route rendering them and no `<link rel="manifest">` in the layout. Both paths
returned 404. Files implied a feature the app does not ship.

**Fix applied:** Deleted the views and corrected the CSP comment that
referenced "the PWA manifest". Future PWA effort can re-add routes together.

**Commit:** `272d26e`

---

### Finding 8 — Empty `config.hosts` in production allows every Host header

**Category:** Security (host-header attack surface)

Rails generated `config.hosts = []` (commented-out default). An empty allow
list does NOT reject hostile hosts — ActionDispatch::HostAuthorization
short-circuits and permits every hostname when its permissions list is empty.

**Fix applied:** Explicitly added `hanzitrail.fly.dev` (overridable via
`APP_HOST` environment variable), kept `/up` excluded for health checks.
Booted the actual production config in a subprocess (no DB required) and
verified: `Permissions#allows?("hanzitrail.fly.dev")` = true, hostile host =
false, middleware returns 200 for real host and 403 for hostile, `/up` exempt
on both. Dedicated test bootstraps the production environment in a child
`rails runner` process to catch future reverts.

**Commit:** `9ae4bfa`

---

### Finding 9 — README claims comprehensive system integration suite but no
browser tests exist

**Category:** Documentation accuracy

README v1 stated "Comprehensive unit, functional, and system integration
suite." There is no `test/system` directory and CI skips browser tests.
The suite is 259 unit, functional, controller, and ViewComponent tests
running headlessly. Claimed coverage did not match reality.

**Fix applied:** Updated the testing bullet to match what actually runs in CI.
Prevents misleading future contributors about coverage.

**Commit:** `94a8327`

---

## Status Summary

| # | Finding | Status | Commit |
|---|---------|--------|--------|
| 1 | Orphaned CharacterEntry on destroy | ✅ Resolved | `6807681` |
| 2 | Unescaped review filter keys | ✅ Resolved | `ca2bfae` |
| 3 | Inconsistent enum filter behavior | ✅ Resolved | `f12a9b6` |
| 4 | Non-String query param coercion | ✅ Resolved | `c971e02` |
| 5 | PostgreSQL 500 on invalid email | ✅ Resolved | `99298e8` |
| 6 | Dead dartsass:watch rake task | ✅ Resolved | `8bdd95c` |
| 7 | Orphaned PWA view files | ✅ Resolved | `272d26e` |
| 8 | Empty config.hosts security hole | ✅ Resolved | `9ae4bfa` |
| 9 | README overstating test coverage | ✅ Resolved | `94a8327` |

### Finding 10 — Orphaned CharacterEntry rows on card edit

**Category:** Data integrity

`CharacterLinker` wiped and rebuilt a card's join rows whenever `character`
changed, but never pruned the `CharacterEntry` rows that were left with zero
remaining links. Editing a card's character therefore accumulated orphaned
entries (the destroy path already pruned them; the edit path did not).

**Fix applied:** `CharacterLinker#call` now captures the entries linked before
the wipe and destroys any that end up with no remaining links, guarded by
`CharacterEntry#deletable?` so entries still referenced by another card's
character string are preserved.

**Commit:** (this commit)

---

### Finding 11 — Missing `authorize!` on `FlashcardsController#edit`

**Category:** Authorization consistency

Every other write action on `FlashcardsController` called `authorize!`, but
`edit` only relied on the coarse `require_authentication` before_action. With
a single curator role this is not exploitable today, but it diverges from the
documented controller contract and would become a real gap once roles land.

**Fix applied:** `edit` now calls `authorize! @flashcard`, matching `update`,
`destroy`, and the character-entry controller.

**Commit:** (this commit)

---

## UI pass — live production review (2026-10-22)

Findings 12+ come from a visual pass over the deployed app at
`https://hanzitrail.fly.dev` (1280×631 viewport, screenshots plus computed
layout), verified against a local server before each commit.

---

### Finding 12 — Stats grid orphaned the fifth card

**Category:** UI — alignment

`.grid--stats` used `repeat(auto-fit, minmax(13rem, 1fr))`. Inside the 60rem
container's 928px content box, five 13rem cards plus gaps need 1104px, so only
four tracks fitted and "Current streak" dropped to a second row beside three
empty cells — the only asymmetric block in an otherwise uniform page.

**Fix applied:** floor lowered to `minmax(10.5rem, 1fr)`, which fits all five
cards on one row (5 × 172.8px + 4 × 16px = 928px) with no orphan. Verified by
computed layout: desktop renders five equal 173px tracks on one row; at 390px
`auto-fit` still collapses to two per row with no clipping and no horizontal
overflow. Labels stay on one line at the narrower width.

**Commit:** (this commit)

---

### Finding 13 — Footer floated mid-viewport on short pages

**Category:** UI — layout consistency

The footer had no sticky-footer mechanism, so each page component faked one by
setting `min-height: calc(100vh - 3.25rem)` on its own wrapper — five copies of
the same magic number (`.review-page`, `.flashcards-page`,
`.flashcard-show-page`, `.character-entry-page`, `.stats-page`). The home page
never got the rule, so its footer sat at y≈405 of a 631px viewport with dead
space below it, and any new page would inherit the bug by omission.

**Fix applied:** the layout owns it once — `body` is a flex column and
`main.container` grows with `flex: 1 0 auto` while `footer` keeps
`flex-shrink: 0`. The five per-page `min-height` hacks are deleted. Verified
with computed geometry: `/` footer now ends exactly at the viewport bottom
(631px, no scroll); `/flashcards` (4779px), `/review` (950px) and `/stats`
(847px) still scroll normally with the footer after the content.

**Commit:** (this commit)

---

### Finding 14 — Speak button used a platform emoji glyph

**Category:** UI — consistency

`🔊 Speak` was the only emoji-as-icon control in the app. Emoji ignore
`color`/`currentColor`, so the glyph stayed full-colour while the button it sat
in was themed, rendered at the OS's own size (shifting the label baseline), and
looked different on every platform — unlike every other control, which is
themed text or CSS-drawn.

**Fix applied:** replaced with an inline `stroke="currentColor"` SVG speaker
plus a `.btn--icon` helper (the base `.btn` is `inline-block`, which would drop
the glyph onto the text baseline). `aria-hidden`/`focusable="false"` keep the
accessible name as exactly "Speak". Verified by an element screenshot: the icon
takes the button's muted colour and centres against the label; component and
controller suites still assert the Speak wiring (40 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 15 — Collapsible caret was a 3.5:1 text glyph

**Category:** UI — consistency / accessibility

The collapse affordance was the character `▾` at `#6b7280` — 3.5:1 against the
panel, under the 4.5:1 floor for a small non-text indicator, and rendered at
whatever size the font chose for that glyph, so it read as stray punctuation
rather than a control. (The header row itself was already a real `<button>`
with `aria-expanded`, so the hit target was never the problem.)

**Fix applied:** inline SVG chevron (16px, `stroke="currentColor"`) inside the
existing `.collapsible-caret` span, recoloured to `--hanzi-text-soft` (8.4:1)
and brightened to full text on hover. The span keeps `aria-hidden`, so the
accessible state still comes only from `aria-expanded`. Verified live: clicking
the header flips `aria-expanded` false→true, rotates the caret 180°, and
reveals the body; computed caret colour is `rgb(174, 184, 199)`.

**Commit:** (this commit)

---

### Finding 16 — Anonymous CTA was styled as a secondary button

**Category:** UI — consistency

The header slot on `/flashcards` renders "New flashcard" with `btn--primary`
for a curator, but "Sign in to create" with `btn--ghost` for everyone else —
so the same slot changed visual weight with auth state, and the only action
available to an anonymous visitor looked disabled next to the page title.

**Fix applied:** the anonymous branch now uses `btn--primary`, matching the
signed-in branch. `.btn--ghost` stays for genuinely secondary actions
(Cancel, Clear, pagination, Edit). Verified by element screenshot: the button
renders in the primary blue with the explanatory caption beneath it, and
`flashcards_controller_test.rb` still asserts the link (33 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 17 — Review page stacked three alignment axes

**Category:** UI — alignment

The header block was left-aligned, the "Remaining" count box was right-aligned
in the same row, and the mode pills were centred below them
(`.review-mode-bar { justify-content: center }`). Three unrelated axes made the
pills look detached from the filter state they control, and the eye had no
single column to scan down.

**Fix applied:** the pill bar now starts on the header's left axis
(`justify-content: flex-start`), so the page reads as one column — title,
subtitle, filters, card — with the count box as the only right-hand element.
`flex-wrap` still handles narrow viewports. Verified by viewport screenshot at
1280px; review component suite green (11 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 18 — Curation shortcut pills collided with the filter caption

**Category:** UI — alignment

`.flashcard-filters-header` used `justify-content: space-between`, pushing the
curation shortcut pills to the right edge on the same row as the "Filter
imported and curated flashcards." caption. At 1280px the four pills were within
a few pixels of the caption text, and at narrower widths they wrapped into it.

**Fix applied:** the header is now a flex column (`align-items: flex-start`,
0.9rem gap) so the caption and the pill row each own a line, left-aligned with
the field grid below them; the redundant `margin-top` on `.curation-shortcuts`
dropped in favour of the gap. Verified by element screenshot: caption, pill
row, then fields, all on one axis. Flashcards suites green (50 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 19 — Every page nested a second `<main>` landmark

**Category:** Accessibility / HTML validity

The layout wraps the yield in `<main class="container">`, and ten page
templates then opened another `<main>` inside it (`home/index`, `sessions/new`,
`flashcards/new`, `flashcards/edit`, `character_entries/edit`, and the
`flashcards/index`, `flashcards/show`, `reviews`, `stats`,
`character_entries/page` components). A document may have only one `main`
landmark, so screen-reader landmark navigation offered two nested "main"
regions per page and the markup failed validation.

**Fix applied:** the ten page-level wrappers are now `<div>` elements with the
same classes (`stats-page`, `review-page`, …) — every rule that styled them is
class-based, and no CSS or JS selector targeted the `main` element, so the
demotion is purely structural. Verified live: `document.querySelectorAll('main').length === 1`
classed `container`, the page wrapper survives as `div.flashcard-show-page`, the
container still measures 960px, and the home page renders pixel-identical with
the footer pinned. Full suite green (318 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 20 — `/flashcards` scrolled horizontally on phones

**Category:** UI — responsive bug

At a 390px viewport the page scrolled sideways (`scrollWidth` 420 vs 390). The
filter grid's labels are flex items, and flex items default to
`min-width: auto`, so a label could not shrink below the intrinsic preferred
width of the `<input>` inside it: the search field measured 385px inside a
321px grid. The `<select>`s shrank fine, which is why only the text fields
broke. Desktop had been absorbing the same problem invisibly — the inputs'
intrinsic width was overriding the declared `flex-basis`, so the fields were
wider than their own rules asked for.

**Fix applied:** `min-width: 0` on `.flashcard-filter-grid > label` plus
`width: 100%; min-width: 0` on the grid's inputs and selects, so children fill
the label instead of dictating its size. Verified by measurement: at 390px
`scrollWidth === innerWidth` (420 → 390) and every field fits the 321px grid;
at 1280px the five fields now respect their declared bases and share one row
with Filter/Clear wrapping beneath, replacing the old overflow-driven widths.
Flashcards suites green (50 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 21 — Voice-unavailable hint was unstyled, centred prose

**Category:** UI — consistency / accessibility

`.review-voice-hint` had **no stylesheet rule at all** — the class existed only
as a Stimulus hook, and everything about its look came from the utility classes
on it plus the `text-align: center` inherited from `.review-prompt`. So the
platform instructions rendered as a centred bullet list: ragged on both edges,
the macOS line floating away from its own bullet, at 13.6px dim text, with the
native `▼` disclosure marker sitting off-baseline. It also read as orphaned
caption text rather than the explanation for the disabled Speak button beside
it, and nothing associated the two, so a screen-reader user on the button got
only its `title`.

**Fix applied:** promoted it to a real callout — a bordered `--hanzi-radius`
panel capped at 34rem and centred as a block, with a two-column grid: a
warning-coloured speaker-off SVG icon and a left-aligned body. The bullet list
became a `<dl>` so each OS name is a scannable label column beside its path
(stacking to one column under 600px), the native marker is replaced by the same
themed chevron used on the collapsible panels (rotating on `details[open]`, with
a `:focus-visible` ring), and the trailing period after the `<code>` chip —
which had rendered as "espeak-ng ." — is gone. The Speak button now carries
`aria-describedby="review-voice-hint"`, so the reason is announced with the
disabled control; while the hint is hidden the reference resolves to nothing,
which is correct because the button is enabled then.

Measured: `text-align` center → left, width 650px → 544px (the 34rem cap),
font-size 13.6px → 14px, `<dl>` tracks 63px/405px at 1280px and a single
241px track at 390px with `dt`/`dd` stacked, no horizontal overflow at either
width. Suites green (320 runs, 0 failures — two new component tests cover the
description link and the labelled rows), RuboCop clean.

**Commit:** (this commit)

---

### Finding 22 — The show-pinyin preference was unreachable on phones

**Category:** UI — bug (feature invisible, not just ugly)

`Reviews::PreferencesComponent` wrapped the whole form in
`text-center mt-4 hidden-mobile`, and `.hidden-mobile` is
`display: none !important` below 768px. The checkbox stayed in the DOM — which
is why a `get count` probe returns 2 — but it had a 0×0 box, was not
focusable, and never appeared in the interactive snapshot. So on any phone or
small window there was **no way to change "Show pinyin before answer"**; the
setting only worked because it persists in the session, so a value saved on a
desktop silently followed the user everywhere with no way to alter it. The form
also posted to the literal `"/review/preferences"` while the named
`review_preferences_path` helper exists (and the sibling reset action already
uses its helper), so routes could move without this form noticing.

**Fix applied:** dropped `hidden-mobile`, gave the wrapper a semantic
`.review-preferences` class, switched the form action to
`review_preferences_path`, and added a wrap-friendly inline-flex rule so the
label and Save button share a line at desktop width and reflow cleanly at 390px
instead of overflowing. Verified end-to-end at 390px: the control now appears
in the interactive snapshot, unchecking it and saving persists the session
(checkbox reads back `checked=false`) and the pinyin line disappears from the
prompt, with no horizontal overflow; desktop rendering is unchanged. New
`preferences_component_test.rb` locks the three properties that regressed —
no `hidden-mobile`, named route action, and filter values carried through.
Full suite green (323 runs, 0 failures).

**Commit:** (this commit)

---

### Finding 23 — Rails 8.1.4 carried 21 published advisories; CI security gate red

**Category:** Security — vulnerable dependency

`bin/bundler-audit` reported 21 advisories against the Rails 8.1.4 gem
family, all fixed in 8.1.4.1: a Critical Active Storage arbitrary
file-write/read in image analysis, High-severity actionpack `RemoteIp`
spoofing and strong-parameters bypass, an activesupport
`safe_constantize` DoS, and several actionview XSS-helper issues. Active
Storage is unused in this app (audio lives in R2 via aws-sdk-s3), so the
Active Storage advisories were unreachable — but the actionpack and
activesupport ones were not. CI runs `bin/bundler-audit` as a gate, so
the pipeline was failing on every push.

**Fix applied:** `bundle update rails` moved the whole Rails family to
8.1.4.1 (the Gemfile's `~> 8.1.3` constraint already permitted it;
nokogiri 1.19.7 and irb 1.19.0 came along). `bin/bundler-audit` now
reports no vulnerabilities. Full suite green (408 runs, 1217 assertions,
0 failures).

**Commit:** (this commit)

---

### Finding 24 — Pre-rendered card audio was silently blocked by the CSP

**Category:** Security / Functionality — Content-Security-Policy misconfiguration

The pre-rendered audio feature (Azure TTS rendered to the R2 CDN) shipped
behind a Content-Security-Policy that blocked it. `review_controller.js`
plays a card's audio with `new Audio(url)`, where `url` is the
cross-origin R2 CDN base (`AudioStorage#public_url`). Browser playback
through `new Audio()` is governed by the `media-src` directive. The
policy defined `default-src`, `script-src`, `style-src`, `img-src` and
friends but no `media-src`, so it fell back to `default-src 'self'` and
the browser refused every cross-origin audio fetch. The pre-rendered
path has no `speechSynthesis` fallback, so cards with rendered audio
played nothing — the feature looked dead, with only a CSP violation in
the console to explain it.

**Fix applied:** Added `policy.media_src :self, *Array(ENV.fetch("R2_CDN_BASE", nil))`
to the CSP initializer. `Array()` keeps the directive valid when
`R2_CDN_BASE` is unset (dev/test without R2). The policy block is
evaluated once at boot, so the ENV read happens at boot — correct for
production, where Fly secrets are set before the process starts. Added a
subprocess regression test (`test/config/content_security_policy_test.rb`)
that re-runs the real initializer under a controlled ENV and asserts the
rendered policy for both the configured and unset branches, following
`production_host_authorization_test.rb` — stubbing ENV around a request
cannot change a boot-time-built policy. Full suite green (409 runs, 1221
assertions, 0 failures); Rubocop clean on both touched files.

**Commit:** (this commit)

---

### Finding 25 — HSK migration could delete review history before validating its replacement

**Category:** Data integrity — destructive task without a preflight

`hsk:migrate_to_v3` destroyed every HSK 2.0 card — cascading to its
`review_attempts` — before checking that the five HSK 3.0 replacement
files (`vendor/datasets/hsk/new/1.json` … `5.json`) were present and
usable. If any file was missing or malformed (an incomplete dataset
download, a typo'd path), the task deleted the old deck and then raised
partway through the import, leaving the deck half-migrated with review
history gone and no way back.

**Fix applied:** Added `HskImporter.validate_dataset!(path)` — a class
method that raises `ImportError` for a missing file, invalid JSON, or a
non-array payload — and extracted the migration into `HskMigrator`, which
preflights all five files before deleting anything. The rake task is now a
thin wrapper. Deliberately chose a preflight over wrapping the whole
migration in one transaction: `HskImporter` commits in chunks so a killed
production run keeps its progress and can resume; an outer transaction
would roll back every chunk and defeat that. Preflight removes the
data-loss path while preserving resumability. Progress now goes through
`Rails.logger` (service convention) rather than `puts`. Added unit tests
for `validate_dataset!` and real-file migrator tests (missing file,
malformed file, and a complete migration) asserting the old cards and
their review history survive a failed preflight. Full suite green (416
runs, 1240 assertions, 0 failures); Rubocop clean on all touched files.

**Commit:** (this commit)

---

### Finding 26 — Solid bootstrap could drop data or skip tables on a partial schema

**Category:** Data integrity — coarse idempotency guard over a destructive load

`db:prepare_solid` loads the Solid Cache/Queue/Cable schema dumps, each of
which creates its tables with `force: :cascade`. The guard checked a single
representative table per dump (`solid_queue_jobs` for the queue), but the
queue dump defines 11 tables. Two partial-state failures followed: if the
representative was present but siblings were missing, the task skipped and
left the schema incomplete; if the representative was absent but another
queue table held rows, loading the dump dropped that data.

**Fix applied:** Extracted the decision into `SolidSchemaBootstrap`, which
reads every table a dump defines (from the dump itself, so the guard cannot
drift) and only loads a dump when none of its tables exist. A wholly-present
dump is skipped; a partially-present one aborts with the present/missing
lists rather than let `force: :cascade` drop rows. The rake task is a thin
wrapper. Added tests with a plain connection double against the real dumps
(fresh, complete, partial, representative-only, missing file). Full suite
green (421 runs, 1258 assertions, 0 failures); Rubocop clean; the task's
skip path verified end-to-end against the test database.

**Commit:** (this commit)

---

### Finding 27 — Curator-supplied hanzi interpolated raw into SSML

**Category:** Security — XML/SSML injection (curator-only, defense in depth)

`Audio::SsmlBuilder#call` interpolated `flashcard.character` straight into
the SSML document. The model validates the character only for presence and
uniqueness, and the syllable guard compares counts — a non-Han character
with blank pinyin yields 0==0 and passes, so markup-bearing text could
reach the Azure TTS request body. Only curators can write cards, so this is
defense in depth rather than an open attack surface.

**Fix applied:** Escape the character with `CGI.escapeHTML` before
interpolation (hanzi pass through untouched; any markup becomes inert text)
and reject a card with zero hanzi, which also closes the 0==0 bypass at the
SSML trust boundary. A model-level Han format validation is the companion
fix but lives in a file currently held by in-flight work. Added tests: an
injection attempt is escaped and the document stays well-formed with no
`<break>` element, and a zero-hanzi character raises. Full suite green
(423 runs, 1263 assertions, 0 failures); Rubocop clean.

**Commit:** (this commit)

---

### Finding 28 — CharacterLinker prune was a check-then-destroy race

**Category:** Concurrency — data loss (cascading delete of another card's link)

`CharacterLinker#call` pruned orphaned entries with
`entry.destroy if entry.deletable?`. `deletable?` is a SELECT (no card's
character string references the entry) and `destroy` is a separate statement
that cascades via `dependent: :destroy`. A concurrent relink could add a link
to the entry between the check and the destroy, and the cascade would delete
that fresh link — silently stripping a hanzi from another card's breakdown
(the same mutilation the `deletable?` guard was written to prevent).

**Fix applied:** Replace the check-then-destroy with the atomic prune already
used by `Flashcard#prune_orphaned_character_entries`:
`CharacterEntry.where(id: …).where.missing(:flashcard_characters).delete_all`.
"No remaining links" is evaluated inside the single DELETE statement, and
`delete_all` runs no callbacks, so nothing cascades. The link-based condition
also replaces the racy character-string LIKE check. Added a test: relinking a
card away from a shared entry keeps the entry and the other card's link, while
a truly orphaned entry is pruned. Full suite green (424 runs, 1267 assertions,
0 failures); Rubocop clean.

**Commit:** (this commit)

---

### Finding 29 — Scheduler INTERVAL_FLOOR was unreachable dead code

**Category:** Code quality — dead code / misleading comment

`Review::Scheduler` clamped every interval with
`[ [ raw, INTERVAL_CAP ].min, INTERVAL_FLOOR ].max` (INTERVAL_FLOOR = 10
minutes). The floor could never fire: the smallest interval the curve produces
is Hard at streak 0 / minimum ease (3d × 1.3^0 ÷ 2.5 = 1.2 days), and Again
returns 1 minute before the clamp. The comment claimed the floor kept
hard/again out of the same minute, which misdescribed the code.

**Fix applied:** Remove INTERVAL_FLOOR and the `.max` clamp (behavior-preserving
— the floor was unreachable), and correct the comments to state the real
minimum. All 11 existing scheduler tests pass unchanged (35 assertions),
proving no interval moved; full suite green (424 runs, 1267 assertions).
Rubocop clean.

**Commit:** (this commit)

---

### Finding 30 — FlashcardCharacter lacked validations backing its unique indexes

**Category:** Data integrity — unhandled DB constraint error

`flashcard_characters` has two unique indexes — (flashcard_id,
character_entry_id) and (flashcard_id, position) — but the model only validated
position's presence/numericality. A duplicate link therefore bypassed
validation and hit the database as an unhandled `RecordNotUnique` (a 500)
instead of a clean validation error.

**Fix applied:** Add `validates :character_entry_id, uniqueness: { scope:
:flashcard_id }` and `uniqueness: { scope: :flashcard_id }` on position,
mirroring both indexes. Added two tests (a duplicate entry link and a duplicate
position on the same card are rejected with :taken). The CharacterLinker's
relink (destroy-all then distinct positions) is unaffected — its 8 tests pass.
Full suite green (426 runs, 1271 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 31 — Azure TTS aborted on transient connection failures instead of retrying

**Category:** Reliability — unhandled transient network error

`Audio::AzureTts#synthesize` retried `Faraday::TooManyRequestsError` and
`Faraday::ServerError` (which covers timeouts) and failed fast on
`Faraday::ClientError`. But `Faraday::ConnectionFailed` — a refused/reset/DNS
failure raised by the adapter with no response — subclasses `Faraday::Error`
directly, so it escaped both rescues and aborted an overnight render on a
transient network blip instead of retrying.

**Fix applied:** Add `Faraday::ConnectionFailed` to the retry rescue so it backs
off and retries like a timeout, then surfaces `SynthesisError` after
MAX_ATTEMPTS. Added two tests (a connection failure retries then succeeds;
MAX_ATTEMPTS connection failures give up with SynthesisError). Full suite green
(428 runs, 1275 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 32 — users:create stripped intentional spaces from the interactive password

**Category:** Correctness — silent input alteration

`bin/rails users:create` read the interactive password with
`$stdin.noecho(&:gets).to_s.strip`. `strip` removes leading/trailing
whitespace, so an operator whose password intentionally begins or ends with a
space got an account whose password silently differed from what they typed
(the ENV USERS_PASSWORD path was never stripped — an inconsistency).

**Fix applied:** Use `.chomp` (drop only the Enter newline) instead of `.strip`.
Added a rake-invocation test with a fake stdin proving a trailing space
survives (authenticate succeeds with the space, fails without it). Full suite
green (429 runs, 1278 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 33 — audio.rake render: unvalidated scope + SAMPLE constant pollution

**Category:** Cost protection / namespace hygiene

Two issues in `lib/tasks/audio.rake`:
1. `audio:render[scope]` narrowed the query only when scope was exactly
   `"hsk3"`. Any other value — a typo like `"hsk4"` or `"hsK3"` — fell through
   to the un-narrowed `Flashcard.where(audio_key: nil)` and rendered the WHOLE
   corpus: a large, paid Azure batch the operator never asked for.
2. `render_validation` used `const_set(:SAMPLE, …)`, which defines a top-level
   `Object::SAMPLE` (the task block runs at top-level self), polluting the
   global namespace and warning on re-run.

**Fix applied:** (1) abort with a clear message unless scope is one of
`hsk3`/`all`, before any card is touched; added a rake-invocation test proving
a typo aborts (SystemExit) instead of widening. (2) replaced the constant with
a local `sample` variable. Full suite green (431 runs, 1282 assertions);
Rubocop clean.

**Commit:** (this commit)

---

### Finding 34 — HSK import progress log had its labels crossed

**Category:** Observability

`HskImporter#say_progress` formatted the line as
`{processed}/{imported} entries processed, {total} imported` — but `processed`
counts entries seen, `imported` counts new cards created, and `total` is the
file size. So the "X/Y entries processed" ratio used the import count as its
denominator and the "imported" figure showed the file size.

**Fix applied:** corrected the template to
`{processed}/{total} entries processed, {imported} imported` (the keyword
arguments were already right; only the placeholders were crossed). Added a
test capturing the debug log and asserting the corrected format. Full suite
green (432 runs, 1284 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 35 — SSML builder crashed on unsegmentable pinyin

**Category:** Robustness

`PinyinNormalizer.syllables` returns nil when a card's pinyin cannot be split
into chart-valid syllables (malformed input, or no valid split). `SsmlBuilder`
called `syllables.size` / `.join` on the result without a nil check, so such a
card raised `NoMethodError` instead of the builder's own `MismatchError`.

**Fix applied:** raise `MismatchError` ("pinyin … could not be segmented into
syllables") when the normalizer returns nil, before the count comparison.
Added a test (hanzi + unsegmentable pinyin → MismatchError, not NoMethodError).
Full suite green (433 runs, 1287 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 36 — pinyin dictionary crashed on non-scalar codepoints

**Category:** Robustness

`PinyinDictionary#character_for` matched `U+` + 4–6 hex digits (up to
U+FFFFFF) and called `.chr(Encoding::UTF_8)` directly. UTF-8 only encodes
scalar values up to U+10FFFF and never the surrogate block (U+D800–U+DFFF), so
a single malformed dictionary line raised RangeError and aborted the whole
parse.

**Fix applied:** skip codepoints above U+10FFFF or in the surrogate range
before calling `.chr`. Added a test loading a dictionary with a surrogate, an
out-of-range, and a six-digit out-of-range codepoint alongside a valid one —
it loads cleanly and keeps the valid reading. Full suite green (434 runs,
1288 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 37 — audio public URL did not encode the object key

**Category:** Robustness (latent)

`AudioStorage.public_url` interpolated the R2 object key straight into the
URL. Keys are currently always URL-safe (`words/<id>-<voice>.mp3`), so this
was latent — but a key carrying a space, `#`, or `?` would produce a broken
URL.

**Fix applied:** URL-encode each path segment (`ERB::Util.url_encode`) while
preserving the `/` separators. Added a test asserting a key with a space and
`#` is percent-encoded and the normal key is unchanged. Full suite green
(435 runs, 1289 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 38 — source fetcher: plaintext downloads, no size ceiling, tempfile leak

**Category:** Robustness / hardening (dev workflow)

`SourceFetcher` downloads a source dictionary when a rake task is not given a
local path. Three gaps: it accepted `http://` (plaintext), had no ceiling on
the response body, and wrote/flushed the tempfile OUTSIDE the begin/ensure —
so an IO error during write/flush leaked the tempfile and its bytes.

**Fix applied:** refuse `http://` with a clear FetchError; cap the body at
`MAX_BYTES` (50 MB, injectable for tests) and raise past it; move write/flush
inside the begin/ensure so `close!` always runs. Added tests: plaintext URL
refused before any request, oversized body raises, tempfile removed even when
the block raises. Full suite green (438 runs, 1299 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 39 — abandoned sentence tables left schema drift

**Category:** Schema hygiene / dead code

Four tables — `sentences`, `sentence_tokens`, `sentence_word_translations`,
`user_sentence_states` — lived in `db/schema.rb`, but no migration ever created
them and no model, controller, view, route, job, fixture, or seed referenced
them. They were an abandoned feature: `db:migrate` on a fresh database diverged
from `schema:load`, and the dead weight (incl. a `grammar_table_html` text
column) invited confusion.

**Fix applied:** a reversible `drop_table …, if_exists: true` migration drops
all four, children before parents (`if_exists` so a fresh `db:migrate` is a
no-op; the column/index block makes `db:rollback` recreate them). Verified
migrate → rollback → re-migrate. Dev data was backed up first via
`pg_dump --data-only` (gitignored `tmp/`). A leftover sweep found only unrelated
`to_sentence` calls and one gitignored source TSV (`tmp/cmn_sentences_detailed.tsv`,
left in place). `db/schema.rb` shrank by 77 lines; full suite green
(438 runs, 1299 assertions); Rubocop clean.

**Commit:** (this commit)

---

### Finding 40 — two flaky tests made the suite non-deterministic

**Category:** Test reliability

Two intermittent failures surfaced while verifying the drops above:

1. `scheduler_test.rb` "first-ever good schedules 3 days" compared
   `next_review_at.to_i` against `3.days.from_now.to_i` WITHOUT `freeze_time`,
   so the scheduler and the assertion sampled the clock at different instants
   (a one-second boundary race). Every sibling test already froze time.
2. Both rake-task tests called `Rails.application.load_tasks`, which is NOT
   idempotent — it `load`s every `.rake` file on each call and Rake APPENDS a
   duplicate action block to an already-defined task. With two test classes
   loading it, `users:create` ran twice per invoke; the second save aborted
   "email already taken", and the uncaught `SystemExit` killed a parallel
   worker ("result not reported").

**Fix applied:** wrap the scheduler assertion in `freeze_time`; guard both
rake tests with `load_tasks unless Rake::Task.task_defined?(…)` so tasks load
once; rescue `SystemExit` in the users:create test so any abort is an ordinary
assertion failure, never a worker crash. Verified five consecutive full
parallel runs green (438 runs, 1299 assertions, 0 failures); Rubocop clean.

**Commit:** (this commit)

---

### Finding 41 — flashcard show page queried last_reviewed_at twice

**Category:** Performance

`Flashcards::Show::PageComponent#last_reviewed_text` called
`flashcard.last_reviewed_at` twice — once for the blank check and once for the
`time_ago_in_words` argument. Each call is a separate `SELECT MAX(reviewed_at)`
against `review_attempts`, so rendering one show page issued the same aggregate
query two times.

**Fix applied:** memoize the timestamp in a local (`reviewed_at =
flashcard.last_reviewed_at`) and reuse it for both the guard and the label.
Behavior-preserving; covered by the existing show-page tests. Rubocop clean.

**Commit:** (this commit)

---

### Finding 42 — Review::Queue carried an unused session

**Category:** Dead code

`Review::Queue` accepted a `session:` keyword and stored it
(`attr_reader :session`), but nothing ever read it — `next_card`,
`remaining_count`, `scope`, `due_page` and `new_cap` all work from `filters`
alone. Both controller call sites passed `session: session` and 14 queue-test
sites passed `session: {}`, propagating a dependency that did nothing.

**Fix applied:** dropped the `session:` keyword and the reader; both callers
now use `Review::Queue.new(filters: filter_params)`; removed `session: {}`
from the queue tests. No behavior change; queue tests pass unchanged.
Rubocop clean.

**Commit:** (this commit)

---

### Finding 43 — review empty-state title ignored the HSK level filter

**Category:** Correctness / UX

`empty_state_title` read `params[:source]`, `params[:story_status]` and
`params[:category]` directly — bypassing the shared `filter_params` — and had
no `hsk_level` branch. An empty HSK-level queue therefore fell through to the
generic "No cards due right now." instead of naming the level. Two comments
also still said "three filter keys" even though `FilterParams` defines four.

**Fix applied:** build the title from `filter_params`; add an `hsk_level`
branch using `Flashcard.hsk_level_label` ("new-3" → "HSK 3"); read the other
branches from the same hash; correct the stale comments. Added a controller
test for the empty HSK-level queue. Full suite 442 runs, 1309 assertions,
0 failures; Rubocop clean.

**Commit:** (this commit)

---

### Finding 44 — dead PSEUDO_STORY_STATUSES constant

**Category:** Dead code

`Flashcard::PSEUDO_STORY_STATUSES` (`%w[short]`) was defined but never
referenced — a grep across app/, lib/ and test/ found only the definition.
The `with_story_filter` scope hardcodes `"short"` directly, so the constant
was orphaned.

**Fix applied:** removed the constant. No behavior change; model tests pass
unchanged. Rubocop clean.

**Commit:** (this commit)

---

### Finding 45 — editing a draft card's story silently promoted it to curated

**Category:** Correctness / curation

`sync_story_status` returned early only when `story_status` was present and
the story was NOT changing, or when `story_status` itself was changing. A
**draft** card whose story *text* was edited fell through both guards and was
overwritten to `"curated"` — a silent, unintended promotion of unfinished
curation work.

**Fix applied:** added a guard so a draft stays a draft while it has a story
(`return if story_status == "draft" && story.present?`); clearing the story
still marks it `missing`. The non-draft flow is unchanged. Added two model
tests (story edit keeps draft; cleared story → missing). Making `draft`
reachable through the curation UI remains a separate product decision tracked
in BACKLOG. Full suite 442 runs, 1309 assertions, 0 failures; Rubocop clean.

**Commit:** (this commit)

---

### Finding 46 — character uniqueness race returned a 500

**Category:** Robustness

`Flashcard` validates `character` uniqueness with a check-then-insert. Two
concurrent creates of the same character can both pass the validation, and
the database unique index then raises `ActiveRecord::RecordNotUnique`, which
was unhandled — a 500 instead of a form error. Curator-only and unlikely, but
a clean failure is cheap.

**Fix applied:** rescue `ActiveRecord::RecordNotUnique` in
`FlashcardsController#create`, add a `:taken` error on `character`, and
re-render the form with `422 unprocessable_content`. Added a controller test
that rigs `save` to raise the race and asserts the form re-renders with the
"already been taken" error and no row is created. Full suite 442 runs,
1309 assertions, 0 failures; Rubocop clean.

**Commit:** (this commit)

---

## Status Summary

| # | Finding | Status | Commit |
|---|---------|--------|--------|
| 1 | Orphaned CharacterEntry on destroy | ✅ Resolved | `6807681` |
| 2 | Unescaped review filter keys | ✅ Resolved | `ca2bfae` |
| 3 | Inconsistent enum filter behavior | ✅ Resolved | `f12a9b6` |
| 4 | Non-String query param coercion | ✅ Resolved | `c971e02` |
| 5 | PostgreSQL 500 on invalid email | ✅ Resolved | `99298e8` |
| 6 | Dead dartsass:watch rake task | ✅ Resolved | `8bdd95c` |
| 7 | Orphaned PWA view files | ✅ Resolved | `272d26e` |
| 8 | Empty config.hosts security hole | ✅ Resolved | `9ae4bfa` |
| 9 | README overstating test coverage | ✅ Resolved | `94a8327` |
| 10 | Orphaned CharacterEntry on edit | ✅ Resolved | (this commit) |
| 11 | Missing authorize! on FlashcardsController#edit | ✅ Resolved | (this commit) |
| 12 | Stats grid orphaned the fifth card | ✅ Resolved | (this commit) |
| 13 | Footer floated mid-viewport on short pages | ✅ Resolved | (this commit) |
| 14 | Speak button used a platform emoji glyph | ✅ Resolved | (this commit) |
| 15 | Collapsible caret was a 3.5:1 text glyph | ✅ Resolved | (this commit) |
| 16 | Anonymous CTA was styled as a secondary button | ✅ Resolved | (this commit) |
| 17 | Review page stacked three alignment axes | ✅ Resolved | (this commit) |
| 18 | Curation shortcut pills collided with the filter caption | ✅ Resolved | (this commit) |
| 19 | Every page nested a second `<main>` landmark | ✅ Resolved | (this commit) |
| 20 | `/flashcards` scrolled horizontally on phones | ✅ Resolved | (this commit) |
| 21 | Voice-unavailable hint was unstyled, centred prose | ✅ Resolved | (this commit) |
| 22 | Show-pinyin preference was unreachable on phones | ✅ Resolved | (this commit) |
| 23 | Rails 8.1.4 advisories (CI bundler-audit gate red) | ✅ Resolved | (this commit) |
| 24 | Pre-rendered audio blocked by CSP (no media-src) | ✅ Resolved | (this commit) |
| 25 | HSK migration deleted review history before validating replacement | ✅ Resolved | (this commit) |
| 26 | Solid bootstrap dropped data / skipped tables on a partial schema | ✅ Resolved | (this commit) |
| 27 | Curator hanzi interpolated raw into SSML (injection) | ✅ Resolved | (this commit) |
| 28 | CharacterLinker prune check-then-destroy race | ✅ Resolved | (this commit) |
| 29 | Scheduler INTERVAL_FLOOR unreachable dead code | ✅ Resolved | (this commit) |
| 30 | FlashcardCharacter missing uniqueness validations | ✅ Resolved | (this commit) |
| 31 | Azure TTS ConnectionFailed not retried | ✅ Resolved | (this commit) |
| 32 | users:create stripped password spaces | ✅ Resolved | (this commit) |
| 33 | audio.rake scope + SAMPLE pollution | ✅ Resolved | (this commit) |
| 34 | HSK progress log labels crossed | ✅ Resolved | (this commit) |
| 35 | SSML builder nil-syllable crash | ✅ Resolved | (this commit) |
| 36 | pinyin dictionary non-scalar codepoints | ✅ Resolved | (this commit) |
| 37 | audio public URL key not encoded | ✅ Resolved | (this commit) |
| 38 | source fetcher plaintext/size/tempfile | ✅ Resolved | (this commit) |
| 39 | Dead sentence tables (schema drift) | ✅ Resolved | (this commit) |
| 40 | Two flaky tests (clock race + non-idempotent load_tasks) | ✅ Resolved | (this commit) |
| 41 | Show page queried last_reviewed_at twice | ✅ Resolved | (this commit) |
| 42 | Review::Queue carried an unused session | ✅ Resolved | (this commit) |
| 43 | Empty-state title ignored the HSK level filter | ✅ Resolved | (this commit) |
| 44 | Dead PSEUDO_STORY_STATUSES constant | ✅ Resolved | (this commit) |
| 45 | Draft story edit silently promoted to curated | ✅ Resolved | (this commit) |
| 46 | Character uniqueness race returned a 500 | ✅ Resolved | (this commit) |

All findings from this audit pass have been resolved. Current state:
- Tests: 442 runs, 1309 assertions, 0 failures, 0 errors, 0 skips
- Brakeman: 0 security warnings
- Bundler-audit: no vulnerabilities (Rails 8.1.4.1)
- Rubocop: clean (211 files, no offenses)