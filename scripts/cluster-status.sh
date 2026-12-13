#!/bin/bash
# Prints a quick health/replication summary of the whole cluster.
set -Eeo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

echo "== Container status =="
docker compose ps

echo
echo "== Primary: pg_stat_replication (should list 2 rows, one per replica) =="
docker compose exec -T postgres-primary \
  psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c \
  "SELECT application_name, client_addr, state, sync_state, replay_lag FROM pg_stat_replication;"

echo
echo "== Primary: replication slots =="
docker compose exec -T postgres-primary \
  psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c \
  "SELECT slot_name, slot_type, active, restart_lsn FROM pg_replication_slots;"

for r in postgres-replica-1 postgres-replica-2; do
  echo
  echo "== $r: recovery status =="
  docker compose exec -T "$r" \
    psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c \
    "SELECT pg_is_in_recovery() AS in_recovery, now() - pg_last_xact_replay_timestamp() AS replication_delay;"
done
