#!/bin/bash
# ==============================================================================
# Called by Patroni once, on the leader, right after the cluster is bootstrapped
# (fresh initdb *or* restore from backup) - therefore everything is idempotent.
# $1 is a connection string for the superuser; the password comes from PGPASSFILE.
#
# Creates:
#   - the PgBouncer auth role + SECURITY DEFINER lookup function (auth_query)
#   - pg_stat_statements
#   - the optional application database (APP_DB)
# ==============================================================================
set -Eeuo pipefail

CONN="$1"
: "${PGBOUNCER_AUTH_USER:?PGBOUNCER_AUTH_USER is required}"
: "${PGBOUNCER_AUTH_PASSWORD:?PGBOUNCER_AUTH_PASSWORD is required}"

echo ">>> [post-bootstrap] creating pgbouncer auth role, lookup function and extensions"

# Values are passed as psql variables and quoted by format(), never spliced
# into SQL text, so passwords may contain any character.
psql "$CONN" -X -v ON_ERROR_STOP=1 \
     -v auth_user="$PGBOUNCER_AUTH_USER" \
     -v auth_pass="$PGBOUNCER_AUTH_PASSWORD" \
     -v app_db="${APP_DB:-}" <<'EOSQL'
SELECT format('CREATE ROLE %I LOGIN', :'auth_user')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'auth_user') \gexec
SELECT format('ALTER ROLE %I WITH LOGIN PASSWORD %L', :'auth_user', :'auth_pass') \gexec

CREATE SCHEMA IF NOT EXISTS pgbouncer;
REVOKE ALL ON SCHEMA pgbouncer FROM PUBLIC;
SELECT format('GRANT USAGE ON SCHEMA pgbouncer TO %I', :'auth_user') \gexec

-- SECURITY DEFINER so the lookup can read pg_shadow while the auth role itself
-- stays unprivileged. valuntil is checked to honour password expiry.
CREATE OR REPLACE FUNCTION pgbouncer.user_lookup(i_username text)
RETURNS TABLE (usename name, passwd text)
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
    SELECT s.usename, s.passwd
    FROM pg_catalog.pg_shadow s
    WHERE s.usename = i_username
      AND (s.valuntil IS NULL OR s.valuntil > current_timestamp);
$$;

REVOKE ALL ON FUNCTION pgbouncer.user_lookup(text) FROM PUBLIC;
SELECT format('GRANT EXECUTE ON FUNCTION pgbouncer.user_lookup(text) TO %I', :'auth_user') \gexec

CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

SELECT format('CREATE DATABASE %I', :'app_db')
WHERE :'app_db' <> ''
  AND NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'app_db') \gexec
EOSQL

echo ">>> [post-bootstrap] done"
