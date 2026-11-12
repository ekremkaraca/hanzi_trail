# Backlog

Known deferred work, each item citing where it came from.

## Product decisions pending

- **`draft` story status is unreachable** — nothing assigns it
  (`sync_story_status` only produces missing/curated; the form doesn't
  permit it), yet filters and badges offer it. Either wire a curation
  workflow that sets it or drop the status. Origin: audit §1.
- **Per-user SRS state (multi-user expansion)** — when a second learner
  needs independent progress, move scheduling state off `flashcards` into
  a per-user join table (`user_card_states`), add `review_attempts.user_id`,
  and scope Scheduler/Queue/Streak/Stats/new-card budget per user. Adding
  `user_id` to attempts alone attributes the log but does not stop
  scheduling interference. Expand/contract migration; see decision §39.
  Origin: auth design discussion; scoped by the Option-0 decision.

## Auth hardening

- **Roles (curator vs admin)** — `manage?` in `ApplicationPolicy` is the
  single insertion point; destroy-only-admin rules slot in without
  touching controllers. Origin: authz design discussion.
- **Invite-code signup** — code from credentials gating a registration
  flow; account creation is CLI-only until then. Origin: authn design.
- **Password-reset mailer** — the Rails generator's mailer was removed
  (no SMTP on Fly). Restore it with `SMTP_*` config; reset links must
  point at the Caddy/prod https origin. CLI reset works meanwhile.
- **Login throttle observability** — rate limiting returns a redirect
  today; consider a flash counter or metrics after a real login exists.
- **Flip REQUIRE_AUTH_FOR_REVIEWS** — the gate exists (`60bd009`) and
  is off by default, so shared card state still moves under anonymous
  practice. Decide when the deployment outgrows trusted visitors, then
  set it as a fly secret; a signed-in-only review flow (user-scoped
  queues, per-user stats) would replace it, not just enable it.

## SRS / learning quality

- **Real interval scheduling** — fixed intervals (1m/1d/3d/7d) ignore
  `review_count` and history; the attempt table already supports
  SM-2-style growth. Rename `difficulty` (it stores the last rating).
  Origin: audit §1.
- **HSK re-import policy** — importer skips persisted cards, so curated
  cards matching HSK data never gain `hsk_level`/`source`. Decide
  backfill semantics. Origin: audit §1.

## Ops / misc

- **Upload body cap mirror** — if uploads ever land, add
  `request_body max_size` to the Caddyfile (comment marks the spot) and
  a Rack-level limiter for prod. Origin: Caddy §8.
- **CSP report endpoint** — add a `report-uri`/Reporting sink if
  violation reports should surface. The `'unsafe-eval'` tightening
  shipped with the Alpine removal (decision log §34). Origin: CSP §5.
- **CJK font note** — headless/CI browsers without CJK fonts render
  tofu boxes; real devices are fine. Cosmetic for screenshot tooling
  only. Origin: browser audit passes.
