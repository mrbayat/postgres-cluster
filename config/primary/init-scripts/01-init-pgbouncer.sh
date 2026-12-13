#!/bin/bash
# ==============================================================================
# Creates the dedicated PgBouncer auth role and a SECURITY DEFINER lookup
# function so PgBouncer can authenticate any Postgres login role via auth_query
# (passwords stay in pg_shadow / SCRAM secrets; userlist.txt only holds the
# auth role). Runs ONLY on first initdb — for an already-bootstrapped volume
# use scripts/ensure-pgbouncer-role.sh instead.
# ==============================================================================
set -e

echo ">>> [init-pgbouncer] creating auth role and user_lookup function"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    CREATE ROLE ${PGBOUNCER_AUTH_USER} WITH LOGIN PASSWORD '${PGBOUNCER_AUTH_PASSWORD}';

    CREATE SCHEMA IF NOT EXISTS pgbouncer;
    REVOKE ALL ON SCHEMA pgbouncer FROM PUBLIC;
    GRANT USAGE ON SCHEMA pgbouncer TO ${PGBOUNCER_AUTH_USER};

    -- SECURITY DEFINER so the lookup can read pg_shadow; owner stays the
    -- superuser. valuntil is checked to honour password expiry (CVE-2025-2291).
    CREATE OR REPLACE FUNCTION pgbouncer.user_lookup(i_username text)
    RETURNS TABLE (usename name, passwd text)
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = pg_catalog, pg_temp
    AS \$\$
    BEGIN
        RETURN QUERY
        SELECT s.usename, s.passwd
        FROM pg_catalog.pg_shadow s
        WHERE s.usename = i_username
          AND (s.valuntil IS NULL OR s.valuntil > current_timestamp);
    END;
    \$\$;

    REVOKE ALL ON FUNCTION pgbouncer.user_lookup(text) FROM PUBLIC;
    GRANT EXECUTE ON FUNCTION pgbouncer.user_lookup(text) TO ${PGBOUNCER_AUTH_USER};
EOSQL

echo ">>> [init-pgbouncer] done"
