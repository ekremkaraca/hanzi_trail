#!/usr/bin/env bash
# Smoke-test a postgres alpine image against the app schema, pg_trgm,
# locale settings, and Rails test suite.
#
# Default: postgres:18-alpine. For 17-alpine:
#   POSTGRES_ALPINE_IMAGE=postgres:17-alpine EXPECTED_PG_MAJOR=17 \
#     ./script/check_postgres_alpine.sh
#
# Note: pg_dump refuses newer server majors. The app Dockerfile currently
# installs Debian trixie's postgresql-client 17.x, so use 17-alpine unless
# the image installs a PG18 pg_dump client.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ENGINE="${CONTAINER_ENGINE:-podman}"
IMAGE="${POSTGRES_ALPINE_IMAGE:-postgres:18-alpine}"
EXPECTED_PG_MAJOR="${EXPECTED_PG_MAJOR:-18}"
PORT="${POSTGRES_ALPINE_PORT:-55432}"
CONTAINER="hanzitrail-pg-alpine-check-$$"
DB_USER="postgres"
DB_PASSWORD="postgres"
DB_NAME="hanzi_trail_test"
PG_LANG="${PG_LANG:-C.UTF-8}"
PARALLEL_WORKERS="${PARALLEL_WORKERS:-2}"
DATABASE_URL="postgres://${DB_USER}:${DB_PASSWORD}@127.0.0.1:${PORT}/${DB_NAME}"
DUMP_FILE="$(mktemp)"

cleanup() {
  rm -f "$DUMP_FILE"
  "$ENGINE" rm -f "$CONTAINER" >/dev/null 2>&1 || true
}
trap cleanup EXIT

pass() { printf 'PASS  %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*" >&2; exit 1; }

sql() {
  "$ENGINE" exec -i -e PGPASSWORD="$DB_PASSWORD" "$CONTAINER" \
    psql -X -v ON_ERROR_STOP=1 -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" -At "$@"
}

echo "== Starting $IMAGE (LANG=$PG_LANG, port=$PORT)"
"$ENGINE" rm -f "$CONTAINER" >/dev/null 2>&1 || true
"$ENGINE" run -d --name "$CONTAINER" \
  -e POSTGRES_USER="$DB_USER" \
  -e POSTGRES_PASSWORD="$DB_PASSWORD" \
  -e POSTGRES_DB="$DB_NAME" \
  -e LANG="$PG_LANG" \
  -p "127.0.0.1:${PORT}:5432" \
  "$IMAGE" \
  postgres \
  -c shared_buffers=64MB \
  -c work_mem=2MB \
  -c maintenance_work_mem=64MB \
  -c max_connections=20 \
  -c jit=off \
  -c effective_cache_size=128MB >/dev/null

# Wait for the final server over TCP. Do not use pg_isready on the local
# socket: the entrypoint's temporary initdb server can answer it early.
ready=0
for _ in $(seq 1 90); do
  if "$ENGINE" exec -e PGPASSWORD="$DB_PASSWORD" "$CONTAINER" \
      psql -X -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" -Atqc 'SELECT 1' \
      >/dev/null 2>&1; then
    ready=1
    break
  fi
  running="$("$ENGINE" inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null || echo false)"
  [[ "$running" == "true" ]] || break
  sleep 1
done
if [[ "$ready" != 1 ]]; then
  echo "Postgres did not become ready" >&2
  "$ENGINE" logs "$CONTAINER" >&2 || true
  exit 1
fi
pass "server accepts TCP connections"

echo "== Server, locale, and extensions"
server_version="$(sql -c 'SHOW server_version')"
read -r encoding collate ctype < <(
  sql -F ' ' -c "SELECT pg_encoding_to_char(encoding), datcollate, datctype FROM pg_database WHERE datname = current_database()"
)
echo "  version=$server_version encoding=$encoding collate=$collate ctype=$ctype"
[[ "$server_version" == "${EXPECTED_PG_MAJOR}."* ]] || fail "expected PostgreSQL ${EXPECTED_PG_MAJOR}.x, got $server_version"
pass "PostgreSQL $EXPECTED_PG_MAJOR"
[[ "$encoding" == "UTF8" ]] || fail "expected UTF8 encoding, got $encoding"
pass "UTF8 encoding"
[[ "$collate" == "C" ]] || fail "expected deterministic C collation, got $collate"
[[ "$ctype" == "C.UTF-8" || "$ctype" == "C" ]] || fail "expected C.UTF-8/C ctype, got $ctype"
pass "deterministic C collation (collate=$collate ctype=$ctype)"

sql -c 'CREATE EXTENSION IF NOT EXISTS pg_trgm;' >/dev/null
ext_version="$(sql -c "SELECT extversion FROM pg_extension WHERE extname='pg_trgm'")"
[[ -n "$ext_version" ]] || fail "pg_trgm extension missing"
sql -c "SELECT show_trgm('hello world') IS NOT NULL" | grep -qx 't' \
  || fail "pg_trgm show_trgm() did not work"
pass "pg_trgm $ext_version works"

echo "== Schema load and Rails tests"
export RAILS_ENV=test
export DATABASE_URL
export PARALLEL_WORKERS
bin/rails db:test:prepare
pass "db:test:prepare"

test_count="$(sql -c "SELECT count(*) FROM schema_migrations")"
[[ "$test_count" -gt 0 ]] || fail "schema_migrations is empty after db:test:prepare"
pass "schema migrated ($test_count migration versions)"

trgm_indexes="$(sql -c "SELECT count(*) FROM pg_indexes WHERE schemaname='public' AND indexdef ILIKE '%gin_trgm_ops%'")"
[[ "$trgm_indexes" -gt 0 ]] || fail "no trigram GIN indexes after schema load"
pass "trigram GIN indexes restored ($trgm_indexes)"

tokens_type="$(sql -c "SELECT data_type FROM information_schema.columns WHERE table_name='flashcards' AND column_name='tokens'")"
[[ "$tokens_type" == "jsonb" ]] || fail "flashcards.tokens expected jsonb, got $tokens_type"
pass "jsonb column works (flashcards.tokens=$tokens_type)"

bin/rails test
pass "Rails test suite"

echo "== pg_dump check"
"$ENGINE" exec -e PGPASSWORD="$DB_PASSWORD" "$CONTAINER" \
  pg_dump -h 127.0.0.1 -U "$DB_USER" -d "$DB_NAME" \
  --schema-only --no-owner --no-privileges > "$DUMP_FILE"
if ! grep -q 'pg_trgm' "$DUMP_FILE"; then
  fail "pg_dump output is missing pg_trgm"
fi
if ! grep -q 'gin_trgm_ops' "$DUMP_FILE"; then
  fail "pg_dump output is missing trigram indexes"
fi
pass "pg_dump schema-only output includes extension and trigram indexes ($(wc -l < "$DUMP_FILE") lines)"

echo "== Runtime stats (informational)"
"$ENGINE" stats --no-stream --format '  memory={{.MemUsage}} cpu={{.CPUPerc}}' "$CONTAINER" || true
# Rails probes per-worker test databases (hanzi_trail_test_0, ...) before
# creating them, which logs expected FATALs. Ignore only those.
fatal_logs="$("$ENGINE" logs "$CONTAINER" 2>&1 \
  | grep -E 'FATAL|PANIC|segfault' \
  | grep -vE 'FATAL:  database "hanzi_trail_test_[0-9]+" does not exist' \
  || true)"
if [[ -n "$fatal_logs" ]]; then
  echo "$fatal_logs" >&2
  fail "fatal database log entries found"
fi
pass "no unexpected FATAL/PANIC entries in server logs"

echo "All PostgreSQL Alpine checks passed."
