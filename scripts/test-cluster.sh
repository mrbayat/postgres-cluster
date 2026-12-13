#!/bin/bash
# ==============================================================================
# End-to-end smoke test through the same path applications use:
#   PgBouncer -> HAProxy -> PostgreSQL
#   1. writes a row through pgbouncer-write (must land on the primary)
#   2. reads it back through pgbouncer-read (must be served by replicas)
#   3. checks the un-pooled HAProxy endpoints and the PgBouncer admin console
# psql runs inside a cluster node, so the host needs no PostgreSQL client.
# ==============================================================================
. "$(dirname "$0")/lib.sh"

node=$(any_node) || die "no PostgreSQL node is running"
db=$(node_env "$node" APP_DB); db="${db:-postgres}"
fail=0

q() {  # q <host> <port> <db> <sql>
  # the superuser password is taken from the container's own environment
  dc exec -T -e PGCONNECT_TIMEOUT=5 "$node" bash -c \
    'PGPASSWORD="$PATRONI_SUPERUSER_PASSWORD" exec psql -X -tA -v ON_ERROR_STOP=1 -U postgres -h "$1" -p "$2" -d "$3" -c "$4"' _ "$@"
}
check() {  # check <description> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "  OK    $1"; else echo "  FAIL  $1 (expected '$2', got '$3')"; fail=1; fi
}

echo ">>> write through pgbouncer-write"
q pgbouncer-write 6432 "$db" "CREATE TABLE IF NOT EXISTS cluster_smoke_test (id bigserial PRIMARY KEY, note text, created_at timestamptz DEFAULT now())" >/dev/null
msg="smoke-$(date +%s)-$RANDOM"
q pgbouncer-write 6432 "$db" "INSERT INTO cluster_smoke_test (note) VALUES ('$msg')" >/dev/null
check "pgbouncer-write reaches the primary" f "$(q pgbouncer-write 6432 "$db" 'SELECT pg_is_in_recovery()')"

echo ">>> read through pgbouncer-read"
sleep 1
row=$(q pgbouncer-read 6432 "$db" "SELECT pg_is_in_recovery()::int || '|' || (SELECT count(*) FROM cluster_smoke_test WHERE note = '$msg')")
check "pgbouncer-read is served by a replica" 1 "${row%%|*}"
check "the new row is visible on the replica" 1 "${row##*|}"

echo ">>> direct HAProxy endpoints"
check "haproxy:5000 is the primary" f "$(q haproxy 5000 postgres 'SELECT pg_is_in_recovery()')"
servers=""
for _ in 1 2 3 4 5 6; do
  row=$(q haproxy 5001 postgres "SELECT pg_is_in_recovery()::int || '|' || inet_server_addr()")
  [ "${row%%|*}" = 1 ] || { echo "  FAIL  haproxy:5001 served by a non-replica (${row##*|})"; fail=1; }
  servers+="${row##*|}"$'\n'
done
check "haproxy:5001 spreads reads over both replicas" 2 "$(sort -u <<<"$servers" | grep -c .)"

echo ">>> PgBouncer admin console"
q pgbouncer-write 6432 pgbouncer "SHOW POOLS" >/dev/null && echo "  OK    SHOW POOLS" || { echo "  FAIL  SHOW POOLS"; fail=1; }

q pgbouncer-write 6432 "$db" "DROP TABLE cluster_smoke_test" >/dev/null

echo
if [ "$fail" = 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; exit 1; fi
