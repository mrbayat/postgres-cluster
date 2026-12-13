#!/bin/bash
# ==============================================================================
# Entrypoint of a cluster node: assembles the Patroni configuration directory,
# starts the backup scheduler in the background and execs Patroni.
#
# Patroni is given a *directory*: every *.yml in it is merged in name order, so
# the read-only base file stays untouched and a restore overlay can be added.
# ==============================================================================
set -Eeuo pipefail

: "${PATRONI_NAME:?PATRONI_NAME is required}"
: "${PATRONI_SUPERUSER_PASSWORD:?PATRONI_SUPERUSER_PASSWORD is required}"
: "${PATRONI_REPLICATION_PASSWORD:?PATRONI_REPLICATION_PASSWORD is required}"
: "${PGDATA:?PGDATA is required}"

CONF_DIR=/tmp/patroni.d
rm -rf "$CONF_DIR"
mkdir -p "$CONF_DIR" "$(dirname "$PGDATA")/pgbackrest-spool"
cp /etc/patroni/patroni.yml "$CONF_DIR/00-base.yml"

# Point-in-time / latest restore. Only has an effect while the cluster is not
# yet initialised in etcd (see scripts/restore.sh); afterwards it is ignored.
if [ "${RESTORE_FROM_BACKUP:-false}" = "true" ]; then
  echo ">>> [entrypoint] RESTORE_FROM_BACKUP=true: a new cluster will be bootstrapped from pgBackRest"
  cat > "$CONF_DIR/10-restore.yml" <<'EOF'
bootstrap:
  method: pgbackrest_restore
  pgbackrest_restore:
    command: /usr/local/bin/bootstrap-restore.sh
    no_params: true
    keep_existing_recovery_conf: true
EOF
fi

/usr/local/bin/backup-scheduler.sh &

exec patroni "$CONF_DIR"
