#!/usr/bin/env bash
#
# create_databases.sh
# ساخت یک لیست از دیتابیس‌ها روی یک PostgreSQL که داخل کانتینر داکر در حال اجراست
#
# نحوه استفاده:
#   ./create_databases.sh db_one db_two db_three
#
# قبل از اجرا PG_USER و PG_PASSWORD را export کن، یا مستقیم پایین مقداردهی کن

set -euo pipefail

# ---------- تنظیمات ----------
CONTAINER_NAME="postgres-primary"      # نام کانتینر
PG_USER="${PG_USER:-postgres}"         # یوزرنیم دیتابیس
PG_PASSWORD="${PG_PASSWORD:-changeme}" # پسورد دیتابیس
# --------------------------------

if [ "$#" -eq 0 ]; then
  echo "استفاده: $0 db1 db2 db3 ..." >&2
  exit 1
fi

DATABASES=("$@")

echo "شروع ساخت دیتابیس‌ها روی کانتینر: ${CONTAINER_NAME}"

# بررسی این‌که کانتینر در حال اجراست
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
  echo "خطا: کانتینر '${CONTAINER_NAME}' در حال اجرا نیست." >&2
  exit 1
fi

for DB_NAME in "${DATABASES[@]}"; do
  echo "----------------------------------------"
  echo "بررسی/ساخت دیتابیس: ${DB_NAME}"

  # چک می‌کنیم که دیتابیس از قبل وجود نداشته باشد (idempotent)
  EXISTS=$(docker exec -e PGPASSWORD="${PG_PASSWORD}" "${CONTAINER_NAME}" \
    psql -U "${PG_USER}" -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'")

  if [ "${EXISTS}" = "1" ]; then
    echo "دیتابیس '${DB_NAME}' از قبل وجود دارد؛ رد شد."
  else
    docker exec -e PGPASSWORD="${PG_PASSWORD}" "${CONTAINER_NAME}" \
      psql -U "${PG_USER}" -c "CREATE DATABASE \"${DB_NAME}\";"
    echo "دیتابیس '${DB_NAME}' با موفقیت ساخته شد."
  fi
done

echo "----------------------------------------"
echo "تمام دیتابیس‌ها بررسی/ساخته شدند."
