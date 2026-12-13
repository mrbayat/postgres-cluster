#!/bin/bash
# One-screen health summary: containers, Patroni topology, replication, backups.
. "$(dirname "$0")/lib.sh"

echo "== Containers =="
dc ps --format 'table {{.Name}}\t{{.Status}}'

node=$(any_node) || die "no PostgreSQL node is running"

echo
echo "== Patroni topology =="
dc exec -T "$node" patronictl list

echo
echo "== Replication (as seen by the primary) =="
psql_primary -d postgres -c \
  "SELECT application_name, state, sync_state, replay_lag,
          pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn)) AS behind
     FROM pg_stat_replication ORDER BY 1;" \
  -c "SELECT slot_name, active, wal_status,
             pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)) AS retained_wal
        FROM pg_replication_slots ORDER BY 1;" \
  -c "SELECT archived_count, failed_count, last_archived_wal, last_archived_time, last_failed_time
        FROM pg_stat_archiver;"

echo "== Backups =="
dc exec -T "$node" pgbackrest info
