#!/bin/sh
# Generate userlist + a concrete pgbouncer.ini from the mounted template, then
# exec PgBouncer. Runs as the image's non-root user; only /tmp is writable.
set -eu

: "${POSTGRES_USER:?}"
: "${POSTGRES_PASSWORD:?}"
: "${POSTGRES_DB:?}"
: "${PGBOUNCER_AUTH_USER:?}"
: "${PGBOUNCER_AUTH_PASSWORD:?}"
: "${PG_HOST:?}"
: "${PG_PORT:?}"
: "${SERVER_IDLE_TIMEOUT:?}"

TEMPLATE="${PGBOUNCER_INI_TEMPLATE:-/etc/pgbouncer/pgbouncer.ini}"

umask 077

# auth_user is used by auth_query; postgres superuser is also listed so the
# admin console (database "pgbouncer") works even if auth_query cannot run.
{
  printf '"%s" "%s"\n' "$PGBOUNCER_AUTH_USER" "$PGBOUNCER_AUTH_PASSWORD"
  printf '"%s" "%s"\n' "$POSTGRES_USER" "$POSTGRES_PASSWORD"
} > /tmp/userlist.txt

sed \
  -e "s/__POSTGRES_DB__/${POSTGRES_DB}/g" \
  -e "s/__POSTGRES_USER__/${POSTGRES_USER}/g" \
  -e "s/__PGBOUNCER_AUTH_USER__/${PGBOUNCER_AUTH_USER}/g" \
  -e "s/__PG_HOST__/${PG_HOST}/g" \
  -e "s/__PG_PORT__/${PG_PORT}/g" \
  -e "s/__SERVER_IDLE_TIMEOUT__/${SERVER_IDLE_TIMEOUT}/g" \
  "$TEMPLATE" > /tmp/pgbouncer.ini

exec /usr/bin/pgbouncer /tmp/pgbouncer.ini
