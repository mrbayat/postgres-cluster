#!/bin/bash
#
# حذف یک یا چند دیتابیس از کلاستر (غیرقابل بازگشت!)
#
# نحوه استفاده:
#   scripts/drop-databases.sh db_one db_two
#   scripts/drop-databases.sh -y db_one db_two     # بدون پرسش تایید
#
. "$(dirname "$0")/lib.sh"

auto_yes=false
if [ "${1:-}" = "-y" ]; then auto_yes=true; shift; fi
[ "$#" -gt 0 ] || die "استفاده: $0 [-y] db1 db2 db3 ..."

for db in "$@"; do
  case "$db" in
    postgres|template0|template1) die "حذف دیتابیس سیستمی '${db}' مجاز نیست." ;;
  esac
done

echo "دیتابیس‌های زیر حذف خواهند شد:"
printf '  - %s\n' "$@"
echo

if [ "$auto_yes" != true ]; then
  read -r -p "مطمئنی؟ این عملیات غیرقابل بازگشت است! (yes/no): " confirm
  [ "$confirm" = "yes" ] || { echo "لغو شد."; exit 0; }
fi

for db in "$@"; do
  # WITH (FORCE) کانکشن‌های فعال را در همان دستور قطع می‌کند (بدون race)
  psql_primary -d postgres -q -v db="$db" <<'SQL'
SELECT format('DROP DATABASE IF EXISTS %I WITH (FORCE)', :'db') \gexec
SQL
  echo "دیتابیس '${db}' حذف شد (یا وجود نداشت)."
done
