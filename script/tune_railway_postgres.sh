#!/usr/bin/env bash
# Tune the Railway PostgreSQL service for HanziTrail's small dataset.
#
# Applies startup flags (shared_buffers=32MB, 20 connections, sync I/O, no
# replication workers, small work_mem/WAL) to the postgres service and
# redeploys it from its image so the settings take effect.
#
# Railway's startCommand replaces the image entrypoint; invoke
# docker-entrypoint.sh explicitly or PostgreSQL refuses to run as root.
#
# Usage: script/tune_railway_postgres.sh [service-name] [environment-name]
set -euo pipefail

SERVICE_NAME="${1:-postgres}"
ENVIRONMENT_NAME="${2:-production}"

START_COMMAND="docker-entrypoint.sh postgres -c shared_buffers=32MB -c max_connections=20 -c io_method=sync -c max_logical_replication_workers=0 -c max_wal_senders=0 -c work_mem=2MB -c maintenance_work_mem=32MB -c effective_cache_size=64MB -c jit=off -c autovacuum_max_workers=2 -c max_wal_size=256MB -c min_wal_size=32MB -c wal_buffers=1MB"

status="$(railway status --json)"
environment_id="$(jq -er --arg name "$ENVIRONMENT_NAME" \
  '.environments.edges[] | select(.node.name == $name) | .node.id' <<<"$status")"
service_id="$(jq -er --arg name "$SERVICE_NAME" \
  '.services.edges[] | select(.node.name == $name) | .node.id' <<<"$status")"

variables="$(jq -n \
  --arg serviceId "$service_id" \
  --arg environmentId "$environment_id" \
  --arg startCommand "$START_COMMAND" \
  '{serviceId: $serviceId, environmentId: $environmentId, input: {startCommand: $startCommand}}')"

railway api \
  'mutation ServiceInstanceUpdate($serviceId: String!, $environmentId: String!, $input: ServiceInstanceUpdateInput!) { serviceInstanceUpdate(serviceId: $serviceId, environmentId: $environmentId, input: $input) }' \
  --variables "$variables"

echo "Updated $SERVICE_NAME startup flags; redeploying from source."
railway redeploy \
  --service "$SERVICE_NAME" \
  --environment "$ENVIRONMENT_NAME" \
  --from-source \
  --yes >/dev/null