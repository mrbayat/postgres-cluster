#!/bin/bash
# ==============================================================================
# Custom entrypoint for REPLICA nodes.
#
# Why this is needed: the stock postgres:15 entrypoint always runs `initdb`
# when PGDATA is empty, which is correct for the primary but wrong for a
# replica - a replica must not have its own independent cluster, it must be
# a byte-for-byte physical copy of the primary made with pg_basebackup.
#
# Behaviour:
#   1st start (empty volume) -> wait for primary -> pg_basebackup -R -S <slot>
#       (this writes standby.signal + primary_conninfo/primary_slot_name into
#        postgresql.auto.conf automatically, inside the data volume)
#   any later start (restart/redeploy, volume already populated) -> the data
#       directory already contains standby.signal, so we skip straight to
#       starting postgres, which reconnects to the primary and resumes
#       streaming automatically. This is what makes replication survive
#       container restarts.
# ==============================================================================
set -Eeo pipefail

: "${PRIMARY_HOST:?PRIMARY_HOST is required}"
: "${PRIMARY_PORT:=5432}"
: "${REPLICATION_USER:?REPLICATION_USER is required}"
: "${REPLICATION_PASSWORD:?REPLICATION_PASSWORD is required}"
: "${REPLICATION_SLOT:?REPLICATION_SLOT is required}"
: "${PGDATA:?PGDATA is required}"

is_pgdata_empty() {
  [ -z "$(ls -A "$PGDATA" 2>/dev/null)" ]
}

wait_for_primary() {
  echo ">>> [replica-entrypoint] waiting for primary ${PRIMARY_HOST}:${PRIMARY_PORT} to accept connections..."
  until PGPASSWORD="$REPLICATION_PASSWORD" pg_isready -h "$PRIMARY_HOST" -p "$PRIMARY_PORT" -U "$REPLICATION_USER" -q; do
    echo "    primary not ready yet, retrying in 2s..."
    sleep 2
  done
  echo ">>> [replica-entrypoint] primary is reachable"
}

clone_from_primary() {
  echo ">>> [replica-entrypoint] PGDATA is empty, cloning from primary with pg_basebackup (slot=${REPLICATION_SLOT})"
  PGPASSWORD="$REPLICATION_PASSWORD" pg_basebackup \
    -h "$PRIMARY_HOST" \
    -p "$PRIMARY_PORT" \
    -D "$PGDATA" \
    -U "$REPLICATION_USER" \
    -Fp -Xs -P -R -S "$REPLICATION_SLOT"
  chmod 0700 "$PGDATA"
  echo ">>> [replica-entrypoint] base backup complete, standby.signal + primary_conninfo written"
}

if is_pgdata_empty; then
  wait_for_primary
  clone_from_primary
else
  echo ">>> [replica-entrypoint] PGDATA already initialized, skipping base backup (standby.signal present, will resume streaming)"
fi

echo ">>> [replica-entrypoint] starting postgres"
exec docker-entrypoint.sh postgres -c config_file=/etc/postgresql/postgresql.conf
