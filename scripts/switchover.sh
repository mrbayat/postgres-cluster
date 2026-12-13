#!/bin/bash
# Planned, zero-data-loss change of the primary (e.g. before maintenance).
#   scripts/switchover.sh            promote the synchronous standby
#   scripts/switchover.sh pg-2       promote a specific node
. "$(dirname "$0")/lib.sh"

l=$(require_leader)
args=(switchover pg-cluster --leader "$l" --force)
[ -n "${1:-}" ] && args+=(--candidate "$1")

dc exec -T "$l" patronictl "${args[@]}"
sleep 5
dc exec -T "$(any_node)" patronictl list
