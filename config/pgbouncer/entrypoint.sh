#!/bin/sh
# Generate userlist.txt + a concrete pgbouncer.ini from the mounted template,
# then exec PgBouncer. Runs as the image's non-root user; only /tmp is writable.
set -eu

: "${PGBOUNCER_AUTH_USER:?}"
: "${PGBOUNCER_AUTH_PASSWORD:?}"
: "${PG_HOST:?}"
: "${PG_PORT:?}"
: "${SERVER_ROUND_ROBIN:=0}"

TEMPLATE="${PGBOUNCER_INI_TEMPLATE:-/etc/pgbouncer/pgbouncer.ini}"

umask 077

# Only the auth role is stored here. Every other user (including the admin
# console user) is authenticated against PostgreSQL through auth_query.
# A double quote inside the password is escaped by doubling it.
escaped_password=$(printf '%s' "$PGBOUNCER_AUTH_PASSWORD" | sed 's/"/""/g')
printf '"%s" "%s"\n' "$PGBOUNCER_AUTH_USER" "$escaped_password" > /tmp/userlist.txt

sed \
  -e "s/__PGBOUNCER_AUTH_USER__/${PGBOUNCER_AUTH_USER}/g" \
  -e "s/__PG_HOST__/${PG_HOST}/g" \
  -e "s/__PG_PORT__/${PG_PORT}/g" \
  -e "s/__SERVER_ROUND_ROBIN__/${SERVER_ROUND_ROBIN}/g" \
  "$TEMPLATE" > /tmp/pgbouncer.ini

exec /usr/bin/pgbouncer /tmp/pgbouncer.ini
