#!/usr/bin/env bash
#
# drop_databases.sh
# حذف یک یا چند دیتابیس روی PostgreSQL که داخل کانتینر داکر در حال اجراست
#
# نحوه استفاده:
#   ./drop_databases.sh db_one db_two db_three
#
#   یا با تایید خودکار (بدون سوال کردن):
#   ./drop_databases.sh -y db_one db_two
#
# قبل از اجرا PG_USER و PG_PASSWORD را export کن، یا مستقیم پایین مقداردهی کن

set -euo pipefail

# ---------- تنظیمات ----------
CONTAINER_NAME="postgres-primary"      # نام کانتینر
PG_USER="${PG_USER:-postgres}"         # یوزرنیم دیتابیس
PG_PASSWORD="${PG_PASSWORD:-changeme}" # پسورد دیتابیس
# --------------------------------

AUTO_YES=false
if [ "${1:-}" = "-y" ]; then
  AUTO_YES=true
  shift
fi

if [ "$#" -eq 0 ]; then
  echo "استفاده: $0 [-y] db1 db2 db3 ..." >&2
  exit 1
fi

DATABASES=("$@")

# بررسی این‌که کانتینر در حال اجراست
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
  echo "خطا: کانتینر '${CONTAINER_NAME}' در حال اجرا نیست." >&2
  exit 1
fi

echo "دیتابیس‌های زیر حذف خواهند شد از کانتینر '${CONTAINER_NAME}':"
printf '  - %s\n' "${DATABASES[@]}"
echo

if [ "${AUTO_YES}" != true ]; then
  read -r -p "مطمئنی؟ این عملیات غیرقابل بازگشت است! (yes/no): " CONFIRM
  if [ "${CONFIRM}" != "yes" ]; then
    echo "لغو شد."
    exit 0
  fi
fi

for DB_NAME in "${DATABASES[@]}"; do
  echo "----------------------------------------"
  echo "بررسی/حذف دیتابیس: ${DB_NAME}"

  EXISTS=$(docker exec -e PGPASSWORD="${PG_PASSWORD}" "${CONTAINER_NAME}" \
    psql -U "${PG_USER}" -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'")

  if [ "${EXISTS}" != "1" ]; then
    echo "دیتابیس '${DB_NAME}' وجود ندارد؛ رد شد."
    continue
  fi

  # قطع کردن کانکشن‌های فعال به این دیتابیس قبل از drop (در غیر این‌صورت drop شکست می‌خورد)
  docker exec -e PGPASSWORD="${PG_PASSWORD}" "${CONTAINER_NAME}" \
    psql -U "${PG_USER}" -tAc \
    "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname='${DB_NAME}' AND pid <> pg_backend_pid();" \
    > /dev/null

  docker exec -e PGPASSWORD="${PG_PASSWORD}" "${CONTAINER_NAME}" \
    psql -U "${PG_USER}" -c "DROP DATABASE \"${DB_NAME}\";"

  echo "دیتابیس '${DB_NAME}' با موفقیت حذف شد."
done

echo "----------------------------------------"
echo "عملیات حذف تمام شد."
