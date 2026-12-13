# ==============================================================================
# PostgreSQL 19 + Patroni + pgBackRest
#
# Built on the official postgres image so the PGDG apt repository is already
# configured. Build once, push to your own registry, then set PG_IMAGE in .env:
#
#   docker compose build pg-1
#   docker tag  postgres-cluster/patroni-pg:19 <registry>/patroni-pg:19
#   docker push <registry>/patroni-pg:19
# ==============================================================================
ARG PG_BASE_IMAGE=postgres:19
FROM ${PG_BASE_IMAGE}

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
        patroni \
        python3-etcd \
        python3-psycopg2 \
        pgbackrest \
        curl; \
    rm -rf /var/lib/apt/lists/*; \
    install -d -o postgres -g postgres -m 0750 \
        /var/lib/pgbackrest /var/lib/postgresql /etc/patroni /run/postgresql

COPY --chmod=0755 entrypoint.sh backup-scheduler.sh post-bootstrap.sh bootstrap-restore.sh /usr/local/bin/

ENV PGDATA=/var/lib/postgresql/pgdata \
    PGBACKREST_STANZA=main \
    PATRONICTL_CONFIG_FILE=/tmp/patroni.d

# Patroni shuts PostgreSQL down cleanly (and releases the leader key) on SIGTERM.
STOPSIGNAL SIGTERM
USER postgres
WORKDIR /var/lib/postgresql
EXPOSE 5432 8008
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
