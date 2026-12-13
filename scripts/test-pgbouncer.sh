#!/bin/bash
# End-to-end test through PgBouncer (the pooled CQRS endpoints):
#   1. writes a row through pgbouncer-write :6432 (primary)
#   2. reads it back through pgbouncer-read  :6433 (replicas via HAProxy)
set -Eeo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

# psql runs inside postgres-primary so the host does not need a local client.
# PgBouncer host ports are 6432 (write) / 6433 (read); inside the network both listen on 6432.
PSQL_WRITE=(docker compose exec -T -e PGPASSWORD="$POSTGRES_PASSWORD" postgres-primary
            psql -h pgbouncer-write -p 6432 -U "$POSTGRES_USER")
PSQL_READ=(docker compose exec -T -e PGPASSWORD="$POSTGRES_PASSWORD" postgres-primary
           psql -h pgbouncer-read -p 6432 -U "$POSTGRES_USER")

echo ">>> PgBouncer WRITE pool (admin console on db 'pgbouncer'):"
"${PSQL_WRITE[@]}" -d pgbouncer -c "SHOW POOLS;"

echo ">>> Creating table via PgBouncer WRITE (primary)..."
"${PSQL_WRITE[@]}" -d "$POSTGRES_DB" -c "CREATE TABLE IF NOT EXISTS pgbouncer_test (id serial PRIMARY KEY, note text, created_at timestamptz DEFAULT now());"

MSG="hello-from-pgbouncer-$(date +%s)"
echo ">>> Inserting row through WRITE pool: $MSG"
"${PSQL_WRITE[@]}" -d "$POSTGRES_DB" -c "INSERT INTO pgbouncer_test (note) VALUES ('$MSG');"

echo ">>> Waiting 2s for streaming replication to catch up..."
sleep 2

echo ">>> Reading through PgBouncer READ 6 times..."
for i in $(seq 1 6); do
  echo "--- read attempt $i ---"
  "${PSQL_READ[@]}" -d "$POSTGRES_DB" -c "SELECT inet_server_addr() AS served_by, pg_is_in_recovery() AS is_replica, note FROM pgbouncer_test ORDER BY id DESC LIMIT 1;"
done

echo
echo ">>> WRITE pool must always hit the primary (is_replica = f):"
"${PSQL_WRITE[@]}" -d "$POSTGRES_DB" -c "SELECT inet_server_addr() AS primary_addr, pg_is_in_recovery() AS is_replica;"

echo
echo "Done. 'is_replica' on WRITE must be 'f'; on READ must be 't'."
