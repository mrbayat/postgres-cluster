#!/bin/bash
# ==============================================================================
# Failover drill - DO NOT run casually on production: it kills the primary.
#
#   1. writes a row, then SIGKILLs the primary container (simulated crash)
#   2. measures how long until writes through pgbouncer-write succeed again
#   3. verifies the row written just before the crash survived (sync replication)
#   4. starts the old primary again and waits until it re-joins as a replica
# ==============================================================================
. "$(dirname "$0")/lib.sh"

old=$(require_leader)
others=(); for n in "${NODES[@]}"; do [ "$n" = "$old" ] || others+=("$n"); done
client="${others[0]}"

q() {
  dc exec -T -e PGCONNECT_TIMEOUT=3 "$client" bash -c \
    'PGPASSWORD="$PATRONI_SUPERUSER_PASSWORD" exec psql -X -tA -v ON_ERROR_STOP=1 -U postgres -h pgbouncer-write -p 6432 -d postgres -c "$1"' _ "$1" </dev/null
}

echo ">>> current primary: $old"
q "CREATE TABLE IF NOT EXISTS failover_drill (id bigserial PRIMARY KEY, note text)" >/dev/null
marker="before-crash-$(date +%s)"
q "INSERT INTO failover_drill (note) VALUES ('$marker')" >/dev/null

echo ">>> killing $old (SIGKILL)"
dc kill "$old" >/dev/null 2>&1
start=$(date +%s)

echo -n ">>> waiting for writes to work again "
until q "INSERT INTO failover_drill (note) VALUES ('after-crash')" >/dev/null 2>&1; do
  echo -n "."
  [ $(( $(date +%s) - start )) -lt 180 ] || { echo; die "no primary after 180s"; }
  sleep 1
done
echo
echo ">>> writes available again after $(( $(date +%s) - start ))s"

new=$(require_leader)
echo ">>> new primary: $new"
[ "$new" != "$old" ] || die "leader did not change"

found=$(q "SELECT count(*) FROM failover_drill WHERE note = '$marker'")
[ "$found" = 1 ] && echo ">>> OK: the row committed before the crash is present (no data loss)" \
                 || die "row committed before the crash is MISSING"

echo ">>> starting $old again, waiting for it to re-join as a replica"
dc start "$old" >/dev/null 2>&1
for _ in $(seq 1 60); do
  if dc exec -T "$old" curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/replica </dev/null 2>/dev/null; then
    echo ">>> OK: $old is a healthy replica again"
    rejoined=1; break
  fi
  sleep 3
done
[ "${rejoined:-0}" = 1 ] || die "$old did not re-join within 3 minutes"

q "DROP TABLE failover_drill" >/dev/null
dc exec -T "$new" patronictl list </dev/null
