#!/bin/bash
# ==============================================================================
# Runs next to Patroni on every node, but only ever acts on the current leader:
#   - creates the pgBackRest stanza (idempotent) so WAL archiving can start
#   - takes the very first full backup as soon as the cluster exists
#   - afterwards one backup per day at BACKUP_TIME: full on BACKUP_FULL_DAY,
#     differential on the other days
#
# The "last run" marker lives in the shared backup volume, so a failover does
# not cause a second backup on the same day.
# ==============================================================================
set -uo pipefail

STANZA="${PGBACKREST_STANZA:-main}"
BACKUP_ENABLED="${BACKUP_ENABLED:-true}"
BACKUP_TIME="${BACKUP_TIME:-02:30}"          # HH:MM in the container's TZ
BACKUP_FULL_DAY="${BACKUP_FULL_DAY:-5}"      # ISO weekday, 1=Monday ... 7=Sunday
MARKER=/var/lib/pgbackrest/.scheduler-last-run

log() { echo ">>> [backup-scheduler] $*"; }

is_leader() { curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/primary 2>/dev/null; }

stanza_ready=false

while true; do
  sleep 30

  if ! is_leader; then
    stanza_ready=false
    continue
  fi

  if [ "$stanza_ready" != true ]; then
    if pgbackrest --stanza="$STANZA" --log-level-console=warn stanza-create; then
      stanza_ready=true
      log "stanza '$STANZA' is ready, WAL archiving is active"
    else
      log "stanza-create failed, retrying"
      continue
    fi
  fi

  [ "$BACKUP_ENABLED" = "true" ] || continue

  today=$(date +%F)
  if [ -f "$MARKER" ]; then
    [ "$(cat "$MARKER" 2>/dev/null)" = "$today" ] && continue
    [ "$(date +%H%M)" -lt "${BACKUP_TIME/:/}" ] && continue
    if [ "$(date +%u)" = "$BACKUP_FULL_DAY" ]; then type=full; else type=diff; fi
  else
    type=full   # no scheduled backup has ever run: take one right away
  fi

  log "starting $type backup"
  if pgbackrest --stanza="$STANZA" --type="$type" backup; then
    echo "$today" > "$MARKER"
    log "$type backup finished"
  else
    log "$type backup FAILED, retrying in 10 minutes"
    sleep 570
  fi
done
