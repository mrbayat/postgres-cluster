#!/bin/bash
# Idempotent: create/update the PgBouncer auth role + lookup function on a
# cluster that was already initialized (init-scripts in docker-entrypoint-initdb.d
# do not re-run once PGDATA exists). Safe to run multiple times.
set -Eeo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a

: "${PGBOUNCER_AUTH_USER:?PGBOUNCER_AUTH_USER missing in .env}"
: "${PGBOUNCER_AUTH_PASSWORD:?PGBOUNCER_AUTH_PASSWORD missing in .env}"

echo ">>> Ensuring PgBouncer auth role '${PGBOUNCER_AUTH_USER}' on primary..."

docker compose exec -T postgres-primary \
  psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" <<-EOSQL
    DO \$\$
    BEGIN
      IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${PGBOUNCER_AUTH_USER}') THEN
        CREATE ROLE ${PGBOUNCER_AUTH_USER} WITH LOGIN PASSWORD '${PGBOUNCER_AUTH_PASSWORD}';
      ELSE
        ALTER ROLE ${PGBOUNCER_AUTH_USER} WITH LOGIN PASSWORD '${PGBOUNCER_AUTH_PASSWORD}';
      END IF;
    END
    \$\$;

    CREATE SCHEMA IF NOT EXISTS pgbouncer;
    REVOKE ALL ON SCHEMA pgbouncer FROM PUBLIC;
    GRANT USAGE ON SCHEMA pgbouncer TO ${PGBOUNCER_AUTH_USER};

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

echo ">>> Done. Replicas pick this up via streaming replication within seconds."
