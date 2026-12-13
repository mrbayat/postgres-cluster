# postgres-cluster

کلاستر PostgreSQL 19 با failover خودکار، connection pooling و backup، برای اجرا با Docker Compose روی یک سرور.

```
اپلیکیشن ──> PgBouncer  (6432 نوشتن / 6433 خواندن)        connection pooling
                └─> HAProxy (5000 نوشتن / 5001 خواندن)     مسیریابی بر اساس نقش نود
                       └─> pg-1 / pg-2 / pg-3               PostgreSQL 19 + Patroni
                              ├─ etcd-1/2/3                 انتخاب leader
                              └─ pgBackRest                 آرشیو WAL و backup
```

| جزء | نقش |
|---|---|
| **Patroni** | روی هر نود اجرا می‌شود؛ اگر primary از کار بیفتد یک replica را خودکار promote می‌کند و نود قبلی را بعد از برگشتن، به‌صورت replica به کلاستر وصل می‌کند. |
| **etcd** (۳ نود) | محل نگهداری «چه کسی leader است». |
| **HAProxy** | از REST API هر نود می‌پرسد primary است یا replica و ترافیک را بر همین اساس می‌فرستد؛ بعد از failover بدون تغییر کانفیگ دنبال primary جدید می‌رود. |
| **PgBouncer** | تا ۱۰٬۰۰۰ اتصال کلاینت را روی حداکثر ۱۰۰ اتصال واقعی به ازای هر دیتابیس جمع می‌کند (transaction pooling). |
| **pgBackRest** | آرشیو پیوستهٔ WAL به‌همراه backup روزانه؛ امکان بازیابی تا هر لحظهٔ دلخواه (PITR). |

## راه‌اندازی

```bash
cp .env.example .env
```

همهٔ رمزها را در `.env` پر کنید. برای ساخت رمز:

```bash
openssl rand -base64 24 | tr -d '/+='
```

شبکه‌ای که اپلیکیشن‌ها روی آن هستند باید وجود داشته باشد (اگر از قبل دارید لازم نیست):

```bash
docker network create shared_network
```

تنظیم کرنل سرور (یک بار، با root). huge pages و چند sysctl را تنظیم می‌کند:

```bash
sudo scripts/host-tuning.sh
```

ساخت ایمیج و بالا آوردن:

```bash
docker compose build pg-1
```

```bash
docker compose up -d
```

بررسی وضعیت و تست سرتاسری:

```bash
scripts/cluster-status.sh
```

```bash
scripts/test-cluster.sh
```

### استفاده از registry خودتان

ایمیج Patroni از `docker/postgres/Dockerfile` ساخته می‌شود (پایه: ایمیج رسمی `postgres:19`، به‌علاوهٔ پکیج‌های `patroni` و `pgbackrest` از مخزن PGDG). بعد از build آن را tag و push کنید و در `.env` مقدار `PG_IMAGE` را روی آدرس registry خودتان بگذارید. آدرس بقیهٔ ایمیج‌ها (`ETCD_IMAGE`، `HAPROXY_IMAGE`، `PGBOUNCER_IMAGE`) و ایمیج پایه (`PG_BASE_IMAGE`) هم در `.env` قابل تغییر است.

## اتصال اپلیکیشن

| مسیر | از داخل شبکهٔ Docker | از روی host | کاربرد |
|---|---|---|---|
| نوشتن (pooled) | `pgbouncer-write:6432` | `BIND_ADDRESS:6432` | مسیر پیش‌فرض اپلیکیشن |
| خواندن (pooled) | `pgbouncer-read:6432` | `BIND_ADDRESS:6433` | کوئری‌های فقط‌خواندنی |
| نوشتن مستقیم | `haproxy:5000` | `BIND_ADDRESS:5000` | migration، `pg_dump`، `LISTEN/NOTIFY`، advisory lock |
| خواندن مستقیم | `haproxy:5001` | `BIND_ADDRESS:5001` | گزارش‌های طولانی |

- پورت‌ها به‌صورت پیش‌فرض فقط روی `127.0.0.1` باز می‌شوند. برای کلاینت‌های بیرون از سرور، `BIND_ADDRESS` را در `.env` روی IP خصوصی سرور بگذارید. پورت‌هایی که Docker منتشر می‌کند قوانین ufw را دور می‌زنند.
- نودهای PostgreSQL و etcd فقط روی شبکهٔ داخلی `cluster` هستند و از بیرون در دسترس نیستند.
- خواندن از replica کمی عقب‌تر از primary است. اگر باید بلافاصله بعد از نوشتن همان داده را بخوانید، از مسیر نوشتن بخوانید.
- اگر هیچ replica سالمی نباشد، مسیر خواندن خودکار به primary می‌رود.

### محدودیت‌های transaction pooling

در مسیر PgBouncer هر تراکنش ممکن است روی یک اتصال متفاوت اجرا شود:

- `SET` در سطح session، `LISTEN`، advisory lock در سطح session و `WITH HOLD` cursor کار نمی‌کنند. برای این‌ها از مسیر مستقیم (`5000`) استفاده کنید.
- prepared statement در سطح پروتکل پشتیبانی می‌شود.
- `statement_timeout` و مشابه آن اگر در startup packet بیایند نادیده گرفته می‌شوند؛ آن‌ها را روی role تنظیم کنید. `scripts/create-app-user.sh` همین کار را می‌کند.

### ساخت یوزر و دیتابیس

یوزر اپلیکیشن را بسازید و مالک یک دیتابیس کنید (رمز پرسیده می‌شود؛ آرگومان سوم `statement_timeout` اختیاری است):

```bash
scripts/create-app-user.sh shop_app shop 30s
```

یوزر جدید بدون ری‌استارت از طریق PgBouncer قابل استفاده است.

```bash
scripts/create-databases.sh db_one db_two
```

```bash
scripts/drop-databases.sh db_one
```

## تنظیمات و منابع

سه نود روی یک سرور ۱۲۸ گیگ / ۳۲ هسته اجرا می‌شوند. چون هر نود ممکن است primary شود، هر سه یکسان تنظیم شده‌اند: بودجهٔ هر نود حدود ۴۰ گیگ است و ۸ گیگ برای سیستم‌عامل و بقیهٔ سرویس‌ها می‌ماند.

| تنظیم | مقدار | محل |
|---|---|---|
| `shared_buffers` | 12GB به ازای هر نود | `config/postgres/postgresql.conf` |
| `effective_cache_size` | 28GB | همان |
| `work_mem` / `maintenance_work_mem` | 32MB / 2GB | همان |
| I/O ناهمگام | `io_method = worker`، ۴ تا ۱۲ worker | همان |
| WAL | فشرده‌سازی zstd، `max_wal_size = 16GB` | همان |
| parallel query | حداکثر ۱۲ worker، ۴ به ازای هر کوئری | همان |
| `max_connections` | 300 | `config/patroni/patroni.yml` (بخش `dcs`) |
| سقف حافظهٔ کانتینر | 40g | `.env` → `PG_MEM_LIMIT` |
| pool | ۴۰ اتصال به ازای هر (یوزر، دیتابیس)، سقف ۱۰۰ به ازای هر دیتابیس | `config/pgbouncer/pgbouncer.ini` |

فرض شده دیسک SSD یا NVMe است (`random_page_cost = 1.1`). برای دیسک چرخان این مقدار و `effective_io_concurrency` را کم کنید.

**اعمال تغییر در `postgresql.conf`:**

```bash
docker compose exec pg-1 patronictl reload pg-cluster
```

برای تنظیم‌هایی که ری‌استارت می‌خواهند (در فایل با `[restart]` مشخص شده‌اند) نودها یکی‌یکی ری‌استارت می‌شوند:

```bash
docker compose exec pg-1 patronictl restart pg-cluster
```

**تنظیم‌هایی که باید روی همهٔ نودها یکسان باشند** (`max_connections`، `max_wal_senders`، `wal_level` و ...) در etcd نگه داشته می‌شوند. بعد از اولین راه‌اندازی، تغییر فایل `patroni.yml` روی آن‌ها اثری ندارد و باید این‌طور ویرایش شوند:

```bash
docker compose exec pg-1 patronictl edit-config
```

**اگر تعداد دیتابیس‌ها زیاد است:** هر PgBouncer تا ۱۰۰ اتصال به ازای هر دیتابیس باز می‌کند و سقف PostgreSQL برابر ۳۰۰ است. با بیش از دو دیتابیس پرترافیک، `max_db_connections` را کم یا `max_connections` را زیاد کنید.

برای محیط کوچک (لپ‌تاپ، staging) در `.env` بگذارید: `PG_CONF=./config/postgres/postgresql.dev.conf` و `PG_MEM_LIMIT=2g`.

## failover

- **خودکار:** اگر primary از کار بیفتد، Patroni بعد از منقضی شدن TTL (۳۰ ثانیه) replica همزمان را promote می‌کند. در تست، نوشتن بعد از حدود ۲۴ ثانیه دوباره برقرار شد.
- **بدون از دست رفتن داده:** `synchronous_mode` فعال است؛ هر commit قبل از تأیید، روی یک replica هم نوشته می‌شود. اگر هیچ replica در دسترس نباشد، Patroni موقتاً به حالت غیرهمزمان برمی‌گردد تا نوشتن متوقف نشود.
- **قطع etcd:** با `failsafe_mode`، تا وقتی نودها همدیگر را می‌بینند primary به کار ادامه می‌دهد.

جابه‌جایی برنامه‌ریزی‌شدهٔ primary (مثلاً قبل از نگهداری):

```bash
scripts/switchover.sh pg-2
```

تمرین failover (primary را kill می‌کند؛ روی production با احتیاط):

```bash
scripts/test-failover.sh
```

## backup و بازیابی

- WAL به‌صورت پیوسته آرشیو می‌شود (حداکثر ۵ دقیقه فاصله).
- اولین backup کامل بلافاصله بعد از راه‌اندازی گرفته می‌شود.
- هر روز ساعت `BACKUP_TIME` یک backup گرفته می‌شود: روز `BACKUP_FULL_DAY` کامل و بقیهٔ روزها differential.
- دو backup کامل آخر نگه داشته می‌شوند (`repo1-retention-full` در `config/pgbackrest/pgbackrest.conf`).

backup دستی و فهرست backupها:

```bash
scripts/backup.sh full
```

```bash
scripts/backup.sh info
```

بازیابی کل کلاستر به آخرین وضعیت آرشیوشده:

```bash
scripts/restore.sh
```

بازیابی به یک لحظهٔ مشخص (مثلاً درست قبل از یک `DROP` اشتباه):

```bash
scripts/restore.sh --time "2026-12-13 14:30:00+03:30"
```

`restore.sh` دادهٔ فعلی هر سه نود و etcd را **پاک می‌کند** و کلاستر را از روی backup دوباره می‌سازد؛ قبل از اجرا تأیید می‌گیرد.

> **مهم:** مخزن backup به‌صورت پیش‌فرض یک volume روی همین سرور است. در برابر خطای انسانی و خرابی داده محافظت می‌کند، ولی اگر خود سرور یا دیسکش از بین برود backup هم از بین می‌رود. `BACKUP_DIR` را در `.env` روی یک دیسک جدا یا mount شبکه‌ای بگذارید (مالک مسیر باید `999:999` باشد)، یا یک مخزن دوم روی S3 به `pgbackrest.conf` اضافه کنید.

## محدودیت‌های اجرای تک‌سروری

هر سه نود و هر سه etcd روی یک ماشین هستند. این معماری در برابر خرابی یک کانتینر، یک پروسه یا volume یک نود مقاوم است، ولی **اگر خود سرور از دسترس خارج شود کل کلاستر از دسترس خارج می‌شود**. برای مقاومت در برابر خرابی سرور، نودها باید روی ماشین‌های جدا باشند.

## مانیتورینگ

- داشبورد HAProxy: `http://127.0.0.1:7000/` (یوزر `admin`، رمز `HAPROXY_STATS_PASSWORD`)
- متریک Prometheus برای HAProxy: `http://127.0.0.1:7000/metrics`
- متریک Prometheus برای Patroni: `http://pg-N:8008/metrics` (داخل شبکهٔ `cluster`)
- آمار کوئری‌ها: افزونهٔ `pg_stat_statements` فعال است.
- آمار pool: به دیتابیس `pgbouncer` روی پورت `6432` وصل شوید و `SHOW POOLS;` بزنید.

## ساختار repo

```
docker-compose.yml
.env.example
docker/postgres/          Dockerfile و اسکریپت‌های داخل ایمیج (entrypoint، زمان‌بند backup، bootstrap)
config/patroni/           patroni.yml
config/postgres/          postgresql.conf (production) و postgresql.dev.conf
config/pgbackrest/        pgbackrest.conf
config/haproxy/           haproxy.cfg
config/pgbouncer/         pgbouncer.ini و entrypoint
scripts/                  اسکریپت‌های عملیاتی
```
