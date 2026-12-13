#!/bin/bash
# Run a pgBackRest backup right now on the current primary.
#   scripts/backup.sh [full|diff|incr]     (default: diff)
#   scripts/backup.sh info                 list backups and the WAL archive range
. "$(dirname "$0")/lib.sh"

type="${1:-diff}"
case "$type" in
  info) dc exec -T "$(any_node)" pgbackrest info; exit ;;
  full|diff|incr) ;;
  *) die "usage: $0 [full|diff|incr|info]" ;;
esac

l=$(require_leader)
echo ">>> $type backup on $l"
dc exec -T "$l" pgbackrest --stanza=main --type="$type" backup
dc exec -T "$l" pgbackrest info
