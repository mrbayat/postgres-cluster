#!/bin/bash
# End-to-end test:
#   1. writes a row through the HAProxy WRITE endpoint (5000)
#   2. reads it back several times through the HAProxy READ endpoint (5001)
#      to show requests are being distributed across replicas
set -Eeo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

export PGPASSWORD="$POSTGRES_PASSWORD"
WRITE="-h 127.0.0.1 -p 5000 -U $POSTGRES_USER -d $POSTGRES_DB"
READ="-h 127.0.0.1 -p 5001 -U $POSTGRES_USER -d $POSTGRES_DB"

echo ">>> Creating table via WRITE endpoint (primary)..."
psql $WRITE -c "CREATE TABLE IF NOT EXISTS ha_test (id serial PRIMARY KEY, note text, created_at timestamptz DEFAULT now());"

MSG="hello-from-write-$(date +%s)"
echo ">>> Inserting row through WRITE endpoint: $MSG"
psql $WRITE -c "INSERT INTO ha_test (note) VALUES ('$MSG');"

echo ">>> Waiting 2s for streaming replication to catch up..."
sleep 2

echo ">>> Reading through READ endpoint 6 times (watch which replica answers via pg_stat_activity / stats page)..."
for i in $(seq 1 6); do
  echo "--- read attempt $i ---"
  psql $READ -c "SELECT inet_server_addr() AS served_by, note FROM ha_test ORDER BY id DESC LIMIT 1;"
done

echo
echo ">>> Confirming the WRITE endpoint always reports the primary's address:"
for i in $(seq 1 3); do
  psql $WRITE -c "SELECT inet_server_addr() AS primary_addr, pg_is_in_recovery() AS is_replica;"
done

echo
echo "Done. If 'served_by' above alternates between two different addresses,"
echo "read load-balancing across replicas is confirmed. 'is_replica' on the"
echo "write endpoint must always be 'f' (false)."
