#!/bin/bash
#
# ساخت یک یا چند دیتابیس روی primary فعلی کلاستر (idempotent)
#
# نحوه استفاده:
#   scripts/create-databases.sh db_one db_two db_three
#
. "$(dirname "$0")/lib.sh"

[ "$#" -gt 0 ] || die "استفاده: $0 db1 db2 db3 ..."

for db in "$@"; do
  # نام دیتابیس به‌صورت متغیر psql پاس داده می‌شود و با format(%I) quote می‌شود
  created=$(psql_primary -d postgres -tA -v db="$db" <<'SQL'
SELECT format('CREATE DATABASE %I', :'db')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'db') \gexec
SQL
)
  if grep -q "CREATE DATABASE" <<<"$created"; then
    echo "دیتابیس '${db}' ساخته شد."
  else
    echo "دیتابیس '${db}' از قبل وجود دارد؛ رد شد."
  fi
done
