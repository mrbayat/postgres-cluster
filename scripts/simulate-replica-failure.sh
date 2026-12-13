#!/bin/bash
# Simulates postgres-replica-1 going down, shows HAProxy stats marking it DOWN,
# confirms reads still succeed (served only by replica-2), then restores it
# and shows it automatically rejoining rotation once healthy again.
set -Eeo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

export PGPASSWORD="$POSTGRES_PASSWORD"
READ="-h 127.0.0.1 -p 5001 -U $POSTGRES_USER -d $POSTGRES_DB"

echo ">>> Current HAProxy backend status (postgres_read):"
curl -s "http://localhost:7000/;csv" | awk -F',' '$1=="postgres_read"{print $1","$2","$18}'

echo
echo ">>> Stopping postgres-replica-1 to simulate a failure..."
docker compose stop postgres-replica-1

echo ">>> Waiting for HAProxy to detect the failure (fall 3 x inter 3s ~ 10s)..."
sleep 12

echo ">>> HAProxy backend status after failure (replica1 should be DOWN):"
curl -s "http://localhost:7000/;csv" | awk -F',' '$1=="postgres_read"{print $1","$2","$18}'

echo
echo ">>> Issuing 4 reads through the READ endpoint - all should now be served by replica-2 only:"
for i in $(seq 1 4); do
  psql $READ -c "SELECT inet_server_addr() AS served_by;" 2>/dev/null | sed -n '3p'
done

echo
echo ">>> Restarting postgres-replica-1..."
docker compose start postgres-replica-1

echo ">>> Waiting for it to catch up on replication and pass health checks (rise 2 x inter 3s + startup)..."
sleep 20

echo ">>> HAProxy backend status after recovery (replica1 should be UP again):"
curl -s "http://localhost:7000/;csv" | awk -F',' '$1=="postgres_read"{print $1","$2","$18}'
