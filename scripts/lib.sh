#!/bin/bash
# Shared helpers - sourced by the other scripts, not executed directly.
set -Eeuo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
[ -f .env ] || { echo "ERROR: .env not found. Run: cp .env.example .env" >&2; exit 1; }
# .env is deliberately NOT sourced: Compose and bash parse quotes and "$"
# differently, so a password could silently differ. Values that are needed are
# read from the environment of the running containers instead (node_env).

NODES=(pg-1 pg-2 pg-3)

dc() { docker compose "$@"; }

die() { echo "ERROR: $*" >&2; exit 1; }

# NOTE: every helper that calls `docker compose exec` redirects stdin from
# /dev/null, otherwise it would swallow a here-document meant for a later psql.

# Prints the first node whose container is running.
any_node() {
  local running n
  running=$(dc ps --status running --services </dev/null 2>/dev/null || true)
  for n in "${NODES[@]}"; do
    if grep -qx "$n" <<<"$running"; then echo "$n"; return 0; fi
  done
  return 1
}

# node_env <node> <VAR>: value of an environment variable inside a container.
node_env() { dc exec -T "$1" printenv "$2" </dev/null 2>/dev/null || true; }

# Prints the node that is currently the primary (asks Patroni on each node).
leader() {
  local n
  for n in "${NODES[@]}"; do
    if dc exec -T "$n" curl -fsS -m 3 -o /dev/null http://127.0.0.1:8008/primary </dev/null 2>/dev/null; then
      echo "$n"; return 0
    fi
  done
  return 1
}

require_leader() { leader || die "no primary found - check: scripts/cluster-status.sh"; }

# psql as superuser on the current primary, over the local socket (no password).
psql_primary() {
  local l; l=$(require_leader)
  dc exec -T "$l" psql -X -v ON_ERROR_STOP=1 -U postgres "$@"
}
