#!/bin/bash
# ==============================================================================
# Disaster recovery: throw the current cluster away and rebuild it from the
# pgBackRest repository (latest state, or a point in time).
#
#   scripts/restore.sh                                  latest archived state
#   scripts/restore.sh --time "2026-12-13 14:30:00+03:30"   state at that moment
#   scripts/restore.sh --set 20261213-023000F           a specific backup
#   add -y to skip the confirmation
#
# What happens:
#   1. all containers are stopped
#   2. the data volumes of pg-1/2/3 and etcd are DELETED (the backup volume is kept)
#   3. pg-1 bootstraps a new cluster from the backup and replays WAL
#   4. pg-2 and pg-3 are rebuilt as replicas of it
# ==============================================================================
. "$(dirname "$0")/lib.sh"

target_time=""; backup_set=""; auto_yes=false
while [ "$#" -gt 0 ]; do
  case "$1" in
    --time) target_time="${2:?--time needs a timestamp}"; shift 2 ;;
    --set)  backup_set="${2:?--set needs a backup label}"; shift 2 ;;
    -y)     auto_yes=true; shift ;;
    *)      die "usage: $0 [--time \"YYYY-MM-DD HH:MM:SS+TZ\"] [--set LABEL] [-y]" ;;
  esac
done

project=$(dc config --format json | sed -n 's/^  "name": "\(.*\)",$/\1/p' | head -1)
[ -n "$project" ] || die "could not determine the compose project name"
volumes=(pg1_data pg2_data pg3_data etcd1_data etcd2_data etcd3_data)

echo "This DELETES the current data of all three nodes and rebuilds the cluster"
echo "from the backup repository${target_time:+ as of: $target_time}${backup_set:+ (backup set: $backup_set)}."
if node=$(any_node); then
  echo
  dc exec -T "$node" pgbackrest info </dev/null || true
fi
echo
if [ "$auto_yes" != true ]; then
  read -r -p "Type 'restore' to continue: " confirm
  [ "$confirm" = "restore" ] || { echo "aborted."; exit 0; }
fi

echo ">>> stopping the cluster"
dc down
for v in "${volumes[@]}"; do
  docker volume rm -f "${project}_${v}" >/dev/null
done

echo ">>> starting etcd and restoring on pg-1"
dc up -d etcd-1 etcd-2 etcd-3
RESTORE_FROM_BACKUP=true RESTORE_TARGET_TIME="$target_time" RESTORE_BACKUP_SET="$backup_set" \
  dc up -d pg-1

echo -n ">>> waiting for pg-1 to finish recovery and become primary (follow: docker compose logs -f pg-1) "
until dc exec -T pg-1 curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/primary </dev/null 2>/dev/null; do
  state=$(docker inspect -f '{{.State.Status}}' pg-1 2>/dev/null || echo missing)
  [ "$state" = running ] || [ "$state" = restarting ] || { echo; die "pg-1 is '$state' - see: docker compose logs pg-1"; }
  echo -n "."
  sleep 5
done
echo
# Recovery-only settings (recovery_target_*, hot_standby=off) are still loaded
# in the running server; one restart of the single node clears them.
echo ">>> pg-1 is primary; restarting it once to drop the recovery settings"
dc exec -T pg-1 patronictl restart pg-cluster pg-1 --force </dev/null >/dev/null
until dc exec -T pg-1 curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/primary </dev/null 2>/dev/null; do sleep 2; done

echo ">>> starting the remaining services"

# --no-recreate: pg-1 keeps running; the restore flag in its environment is
# ignored from now on because the cluster is initialised.
dc up -d --no-recreate

echo ">>> done. Replicas are being rebuilt - watch with: scripts/cluster-status.sh"
echo ">>> take a fresh full backup once they are streaming: scripts/backup.sh full"
