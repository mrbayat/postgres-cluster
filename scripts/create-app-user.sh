#!/bin/bash
#
# ساخت (یا به‌روزرسانی رمز) یک یوزر اپلیکیشن و دادن مالکیت یک دیتابیس به او.
# یوزر بلافاصله از طریق PgBouncer قابل استفاده است (auth_query).
#
# نحوه استفاده:
#   scripts/create-app-user.sh <user> <database> [statement_timeout]
#   رمز از متغیر APP_USER_PASSWORD خوانده می‌شود؛ اگر خالی باشد پرسیده می‌شود.
#
. "$(dirname "$0")/lib.sh"

user="${1:-}"; db="${2:-}"; stmt_timeout="${3:-}"
[ -n "$user" ] && [ -n "$db" ] || die "استفاده: $0 <user> <database> [statement_timeout]"

password="${APP_USER_PASSWORD:-}"
if [ -z "$password" ]; then
  read -r -s -p "رمز برای '${user}': " password; echo
fi
[ -n "$password" ] || die "رمز نمی‌تواند خالی باشد."

"$(dirname "$0")/create-databases.sh" "$db"

psql_primary -d postgres -q -v u="$user" -v p="$password" -v db="$db" -v st="$stmt_timeout" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN', :'u')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'u') \gexec
SELECT format('ALTER ROLE %I WITH LOGIN PASSWORD %L', :'u', :'p') \gexec
SELECT format('ALTER DATABASE %I OWNER TO %I', :'db', :'u') \gexec
SELECT format('ALTER ROLE %I SET statement_timeout = %L', :'u', :'st') WHERE :'st' <> '' \gexec
SQL

echo "یوزر '${user}' آماده است و مالک دیتابیس '${db}' شد."
