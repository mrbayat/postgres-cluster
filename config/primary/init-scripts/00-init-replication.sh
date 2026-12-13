#!/bin/bash
# ==============================================================================
# Runs automatically ONLY on the very first initialization of the primary's
# data directory (standard postgres:15 image behaviour for
# /docker-entrypoint-initdb.d/*.sh). It will NOT run again on restarts because
# by then PGDATA is no longer empty.
# ==============================================================================
set -e

echo ">>> [init-replication] creating replication role, health-check role and physical slots"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    -- Dedicated role used exclusively for streaming replication (pg_basebackup +
    -- WAL streaming). No login to application databases needed.
    CREATE ROLE ${REPLICATION_USER} WITH REPLICATION LOGIN PASSWORD '${REPLICATION_PASSWORD}';

    -- Minimal-privilege role used only by HAProxy's pgsql-check health probe.
    CREATE ROLE ${HAPROXY_CHECK_USER} WITH LOGIN PASSWORD '${HAPROXY_CHECK_PASSWORD}';

    -- One physical replication slot per replica. Slots guarantee the primary
    -- retains the WAL a replica still needs, even if the replica is briefly
    -- offline, preventing "requested WAL segment has already been removed"
    -- errors after restarts.
    SELECT pg_create_physical_replication_slot('replica1_slot');
    SELECT pg_create_physical_replication_slot('replica2_slot');
EOSQL

echo ">>> [init-replication] done"
