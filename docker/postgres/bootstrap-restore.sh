#!/bin/bash
# ==============================================================================
# Patroni custom bootstrap method (enabled by RESTORE_FROM_BACKUP=true):
# instead of initdb, the new cluster's data directory is restored from the
# pgBackRest repository. pgBackRest writes the recovery settings itself;
# Patroni then starts PostgreSQL, waits for recovery to end and takes over.
#
#   RESTORE_TARGET_TIME  empty  -> replay every archived WAL (latest state)
#                        set    -> stop at that timestamp, e.g.
#                                  "2026-12-13 14:30:00+03:30"
#   RESTORE_BACKUP_SET   optional backup label to restore from
# ==============================================================================
set -Eeuo pipefail

STANZA="${PGBACKREST_STANZA:-main}"
args=(--stanza="$STANZA" --pg1-path="$PGDATA")

if [ -n "${RESTORE_BACKUP_SET:-}" ]; then
  args+=(--set="$RESTORE_BACKUP_SET")
fi

if [ -n "${RESTORE_TARGET_TIME:-}" ]; then
  echo ">>> [bootstrap-restore] point-in-time restore to: ${RESTORE_TARGET_TIME}"
  args+=(--type=time --target="$RESTORE_TARGET_TIME" --target-action=promote)
else
  echo ">>> [bootstrap-restore] restoring to the latest archived state"
fi

exec pgbackrest "${args[@]}" restore
