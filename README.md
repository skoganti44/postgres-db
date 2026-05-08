# postgres-db

Shared **Postgres 16 + pgAdmin 4** stack for the e-commerce platform. Owns the
canonical schema for `ecommercedb` and the seed data that both backend
services consume.

The two backends ([Java Spring Boot](https://github.com/skoganti44/e-commerce-application/tree/main/E_Commerce_Website)
and [Go](https://github.com/skoganti44/E_Commerce_Website_Go)) are stateless
processes that both point at this Postgres via `DB_URL`.

```
[ Java app ]----+
[ Go app   ]----+--- :5432 --> [ this repo: Postgres 16 ]
                |                       |
                |                       +--- :5050 ---> [ this repo: pgAdmin 4 ]
[ frontend ]----+
                |
                +--- HTTP --> [ Java OR Go ]
```

---

## Quick start

Pre-reqs: Docker Desktop running.

```powershell
git clone https://github.com/skoganti44/postgres-db.git
cd postgres-db
.\scripts\up.ps1
```

After ~10 seconds you'll see:

```
Postgres : localhost:5432  (user=postgres, db=ecommercedb)
pgAdmin  : http://localhost:5050  (login: admin@dhati.local / admin)
```

Open <http://localhost:5050>, log in, and you'll see the `ecommerce (compose)`
server pre-loaded in the left tree. Click it, enter the Postgres password
(`Disney@1701` by default), and you're connected.

---

## Connecting from the backend services

**Go service** ([../E_Commerce_Website_Go](https://github.com/skoganti44/E_Commerce_Website_Go))

```powershell
cd ..\E_Commerce_Website_Go
$env:DB_URL = "postgres://postgres:Disney%401701@localhost:5432/ecommercedb?sslmode=disable"
$env:PORT   = "8081"
go run .
```

**Java service** ([../E_Commerce_Website](https://github.com/skoganti44/e-commerce-application/tree/main/E_Commerce_Website))

The defaults in `application.properties` already point at `localhost:5432`, so
no change is needed:

```powershell
cd ..\E_Commerce_Website
.\mvnw.cmd spring-boot:run
```

> **Don't run two Postgres at once.** Both backends ship their own embedded
> `db:` service in their `docker-compose.yml`. They all want host port `5432`.
> Pick one. If you're using this repo (recommended), do **not** also run
> `docker compose up` inside the backend folders.

---

# Detailed walkthrough

The rest of this README explains every file in this repo — not just *what*
it does, but *why* it's shaped the way it is. If you just wanted to start
the stack, you're done; the rest is for understanding.

## 1. The big picture — why a separate folder?

Before this stack existed, the schema lived in two places:

- `E_Commerce_Website/sql/` (Java service)
- `E_Commerce_Website_Go/sql/` (Go service, copied from Java's)

Two copies = two sources of truth = guaranteed drift the first time someone
edits one and forgets the other. Plus, both backends'
`docker-compose.yml` files spin up their *own* Postgres on `:5432`. Running
both at once means a port collision.

**`postgres-db/` solves both problems.** It owns the canonical schema and runs
the only Postgres you need. The two backends become stateless processes that
point at it via `DB_URL`. Anyone joining the project starts here:

```
1. cd postgres-db; .\scripts\up.ps1   ← brings up DB + pgAdmin
2. pick a backend (Java or Go), point it at localhost:5432, run it
3. point the frontend at the backend you picked
```

Three commands, three components, zero overlap.

## 2. Folder layout

```
postgres-db/
├── docker-compose.yml        ← orchestration: postgres + pgadmin
├── .env.example              ← credentials/port template (copy to .env)
├── .gitignore                ← keep .env and backups out of git
├── init/                     ← *.sql applied on first DB boot
│   ├── 01_schema.sql         ← tables, sequences, FKs, indexes
│   ├── 02_data.sql           ← seed users, roles, products
│   ├── 03_kitchen_seed.sql   ← demo kitchen data
│   └── 04_discount_cakes_cookies.sql
├── pgadmin/
│   └── servers.json          ← pre-registers connections in the pgAdmin UI
├── scripts/                  ← PowerShell helpers
│   ├── up.ps1
│   ├── down.ps1
│   ├── reset.ps1
│   ├── backup.ps1
│   ├── restore.ps1
│   ├── psql.ps1
│   └── logs.ps1
├── backups/                  ← pg_dump output lands here (gitignored)
│   └── .gitkeep
└── README.md
```

The numeric prefixes on `init/*.sql` matter — Postgres'
`docker-entrypoint-initdb.d` runs files **in lexical order**. Schema must run
before seed, so schema is `01`. Conversely, kitchen seed depends on the seed
users existing, so it's `03` after `02_data.sql`.

## 3. `docker-compose.yml` — line by line

### Why two services share one network

```yaml
services:
  db:        ...
  pgadmin:   ...
networks:
  pg:
    name: ecommerce_pg_net
```

Both containers join the `pg` network. Inside that network, containers can
resolve each other by **service name**: pgAdmin reaches Postgres at hostname
`db`, port `5432` — no IP, no DNS server, just docker's built-in service
discovery.

The named external `ecommerce_pg_net` makes the network discoverable by name
from `docker network ls` and easier to reference if you ever spin up the
backend containers and want them on the same wire.

### The `db` service

```yaml
db:
  image: postgres:16-alpine
  container_name: ecommerce_postgres
  restart: unless-stopped
  environment:
    POSTGRES_DB: ${POSTGRES_DB:-ecommercedb}
    POSTGRES_USER: ${POSTGRES_USER:-postgres}
    POSTGRES_PASSWORD: ${POSTGRES_PASSWORD:-Disney@1701}
```

- **`postgres:16-alpine`**: Postgres 16 on Alpine Linux. Alpine is ~75 MB vs
  ~320 MB for the default Debian image. Smaller pull, faster cold-start. The
  Postgres binaries are identical.
- **`${VAR:-default}`** is docker-compose env-var interpolation: read `VAR`
  from `.env` or the shell, fall back to the literal default.
- **`restart: unless-stopped`**: if the container crashes, Docker brings it
  back. If you `docker compose down` it stays down. Right policy for a dev DB.

```yaml
  ports:
    - "${POSTGRES_HOST_PORT:-5432}:5432"
```

Maps host port `5432` (left) → container port `5432` (right). When your
Java/Go app on the host connects to `localhost:5432`, it lands in this
container. If port `5432` is taken, set `POSTGRES_HOST_PORT=5433` in `.env`
and the app's `DB_URL`, and you're unblocked.

```yaml
  volumes:
    - pgdata:/var/lib/postgresql/data
    - ./init:/docker-entrypoint-initdb.d:ro
```

- **`pgdata:/var/lib/postgresql/data`**: a *named volume*. Postgres writes its
  data here. `docker compose down` keeps the volume; `docker compose down -v`
  deletes it.
- **`./init:/docker-entrypoint-initdb.d:ro`**: a *bind mount* — your local
  `init/` directory shows up inside the container, **read-only**. The
  official Postgres image runs every `*.sql` and `*.sh` it finds there
  **once, on first boot, when the data directory is empty**. This is how the
  schema and seed get applied automatically. The catch: it does **not**
  re-run on subsequent boots, so to re-seed you have to wipe the volume
  (`down -v` or `reset.ps1`).

```yaml
  healthcheck:
    test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER:-postgres} -d ${POSTGRES_DB:-ecommercedb}"]
    interval: 5s
    timeout: 3s
    retries: 10
```

Docker runs `pg_isready` every 5 s; once it succeeds, the container is marked
**healthy**. `pgadmin` has `depends_on: db: condition: service_healthy`, so
pgAdmin won't start until Postgres is ready to accept connections — no more
"connection refused" first-boot races.

### The `pgadmin` service

```yaml
pgadmin:
  image: dpage/pgadmin4:latest
  environment:
    PGADMIN_DEFAULT_EMAIL: ${PGADMIN_EMAIL:-admin@dhati.local}
    PGADMIN_DEFAULT_PASSWORD: ${PGADMIN_PASSWORD:-admin}
    PGADMIN_CONFIG_SERVER_MODE: "False"
    PGADMIN_CONFIG_MASTER_PASSWORD_REQUIRED: "False"
```

- The default email/password create the pgAdmin login on first run.
  Single-user dev tool — dumb defaults are fine.
- **`PGADMIN_CONFIG_SERVER_MODE: "False"`** flips pgAdmin into "desktop"
  mode: one user, less paranoid session handling.
- **`PGADMIN_CONFIG_MASTER_PASSWORD_REQUIRED: "False"`** suppresses pgAdmin's
  "set a master password" prompt. Fine for local dev — never `False` in
  production.

```yaml
  ports:
    - "${PGADMIN_HOST_PORT:-5050}:80"
  volumes:
    - pgadmin_data:/var/lib/pgadmin
    - ./pgadmin/servers.json:/pgadmin4/servers.json:ro
```

pgAdmin listens on port 80 inside the container; we publish it as `5050` on
the host. `pgadmin_data` persists your saved queries and preferences across
restarts. `servers.json` (next section) seeds the connection list.

## 4. `pgadmin/servers.json` — pre-loading the connection

Without this file, you'd manually click `Add New Server` on first launch and
fill in `db`, `5432`, `postgres`, etc. We pre-populate it:

```json
{
  "Servers": {
    "1": {
      "Name": "ecommerce (compose)",
      "Host": "db",
      "Port": 5432,
      "Username": "postgres",
      "MaintenanceDB": "ecommercedb",
      ...
    },
    "2": {
      "Name": "ecommerce (host machine)",
      "Host": "host.docker.internal",
      ...
    }
  }
}
```

- **Entry 1 (`Host: db`)**: connects pgAdmin to the Postgres in the *same
  compose stack*. Uses docker's service-name DNS, so it works regardless of
  whether host port `5432` is reachable.
- **Entry 2 (`Host: host.docker.internal`)**: a special Docker Desktop
  hostname that resolves, from inside a container, to the host machine.
  Useful if you'd rather run pgAdmin from this stack but point it at a
  Postgres installed natively on Windows.

The password isn't in here on purpose — pgAdmin won't accept a plaintext
password in `servers.json` for security reasons. You type it once when you
first click Connect, then pgAdmin remembers it.

## 5. `.env.example` and `.env`

```ini
POSTGRES_DB=ecommercedb
POSTGRES_USER=postgres
POSTGRES_PASSWORD=Disney@1701
POSTGRES_HOST_PORT=5432
PGADMIN_EMAIL=admin@dhati.local
PGADMIN_PASSWORD=admin
PGADMIN_HOST_PORT=5050
```

- **`.env.example`** is committed. It's a template — show people what's
  possible, never the real values.
- **`.env`** is gitignored. Each developer copies the example and edits if
  needed.

The compose file reads `.env` automatically — `${POSTGRES_PASSWORD:-Disney@1701}`
first looks in `.env`, then falls back. So you can change the password by
editing one line in `.env`, no compose-file edit.

| Variable | Default | Notes |
| --- | --- | --- |
| `POSTGRES_DB` | `ecommercedb` | DB name created on first boot |
| `POSTGRES_USER` | `postgres` | Superuser |
| `POSTGRES_PASSWORD` | `Disney@1701` | Superuser password |
| `POSTGRES_HOST_PORT` | `5432` | Host port for Postgres |
| `PGADMIN_EMAIL` | `admin@dhati.local` | pgAdmin login |
| `PGADMIN_PASSWORD` | `admin` | pgAdmin login |
| `PGADMIN_HOST_PORT` | `5050` | Host port for pgAdmin UI |

## 6. The `init/*.sql` files

These are **byte-for-byte copies** of the SQL files that already work for the
Java service, just renumbered with `03_` and `04_` prefixes so Postgres
applies them in dependency order:

```
01_schema.sql                  ← CREATE TABLE, CREATE SEQUENCE, ALTER ... ADD CONSTRAINT
02_data.sql                    ← INSERT INTO Users, Roles, Products
03_kitchen_seed.sql            ← INSERT INTO daily_stock, supplies
04_discount_cakes_cookies.sql  ← sample discount campaigns
```

Postgres runs every `.sql` file in `/docker-entrypoint-initdb.d/` in
alphabetical order on **first boot only** (when the data volume is empty).
After that, the volume has data, and the init scripts are silently skipped on
every subsequent boot.

This is why `reset.ps1` exists — to bring back the "first boot" state.

## 7. The PowerShell scripts

Each script is small and does one thing. They're PowerShell because the
target machine is Windows; they all start with the same two lines:

```powershell
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)
```

- **`$ErrorActionPreference = "Stop"`**: by default PowerShell warns and
  continues on errors. This makes errors fatal, so a failed
  `docker compose` doesn't silently move past and confuse you.
- **`Set-Location ...`**: `$PSScriptRoot` is the directory containing the
  script (`scripts/`); `Split-Path -Parent` walks up to `postgres-db/`. Net
  effect: the script always runs from the folder containing
  `docker-compose.yml`, no matter where you `cd`'d before invoking it.

| Script | What it does |
| --- | --- |
| `up.ps1` | Brings up Postgres + pgAdmin; waits for the DB healthcheck. Auto-creates `.env` from template if missing. |
| `down.ps1` | Stops the stack. Pass `-Wipe` to drop volumes and re-init on next up. |
| `reset.ps1` | Drops all data and re-runs `init/*.sql`. Asks for confirmation unless `-Force`. |
| `backup.ps1` | `pg_dump` the live DB to `backups/ecommercedb-<timestamp>.sql`. |
| `restore.ps1` | Restore a `backups/*.sql` file (newest by default). Prompts unless `-Force`. |
| `psql.ps1` | Opens an interactive `psql` shell inside the container. |
| `logs.ps1 [service]` | Tail logs (`db` or `pgadmin`, default both). |

### `up.ps1`

```powershell
if (-not (Test-Path .env)) {
    Copy-Item .env.example .env
    Write-Host ".env did not exist — created from .env.example." -ForegroundColor Yellow
}
docker compose up -d

$tries = 0
while ($tries -lt 30) {
    $health = (docker inspect --format='{{.State.Health.Status}}' ecommerce_postgres 2>$null)
    if ($health -eq 'healthy') { break }
    Start-Sleep -Seconds 2
    $tries++
}
```

Polls Docker's healthcheck status for up to 60 s. The `2>$null` swallows the
error you get if the container hasn't been created yet. Once Postgres is
healthy, prints the connection info in green so you know it's ready before
opening pgAdmin.

### `down.ps1`

```powershell
param([switch]$Wipe)
if ($Wipe) { docker compose down -v } else { docker compose down }
```

`down` keeps your data; `down -Wipe` removes the volume. The two-flag
distinction matters: people accidentally `-v` themselves into reseeding all
the time. Making `-Wipe` opt-in protects you.

### `reset.ps1`

```powershell
param([switch]$Force)
if (-not $Force) {
    $confirm = Read-Host "This will DELETE all data ... Type 'yes' to continue"
    if ($confirm -ne 'yes') { exit 0 }
}
docker compose down -v
& "$PSScriptRoot\up.ps1"
```

The convenience combo: down with volume wipe, then up. Asks before
destroying data unless you say `-Force`. `& "$PSScriptRoot\up.ps1"` invokes
the up script as a child process — guarantees the up flow (env auto-create,
health-wait) runs after the wipe.

### `backup.ps1`

```powershell
$ts = Get-Date -Format "yyyyMMdd-HHmmss"
$file = "backups/ecommercedb-$ts.sql"
docker compose exec -T db pg_dump -U postgres -d ecommercedb --no-owner --no-privileges |
    Out-File -FilePath $file -Encoding utf8
```

- **`docker compose exec -T db ...`** runs `pg_dump` *inside* the running
  Postgres container. The `-T` disables TTY allocation — required when
  piping output, otherwise Docker tries to attach a terminal and weirdness
  ensues.
- **`--no-owner --no-privileges`**: strips owner/grant statements from the
  dump. Makes the backup portable across Postgres installs.
- **`Out-File -Encoding utf8`**: PowerShell's default encoding is UTF-16 LE
  with a BOM, which `psql` chokes on when you try to restore. Forcing UTF-8
  keeps the file portable.

The script also sanity-checks the file size after dumping — under 1 KB and
it warns and exits non-zero. A real `ecommercedb` dump is 30+ KB.

### `restore.ps1`

```powershell
if (-not $File) {
    $latest = Get-ChildItem -Path backups -Filter *.sql |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $File = $latest.FullName
}

docker compose exec -T db psql -U postgres -d postgres -c "DROP DATABASE IF EXISTS ecommercedb;"
docker compose exec -T db psql -U postgres -d postgres -c "CREATE DATABASE ecommercedb;"
Get-Content $File -Raw | docker compose exec -T db psql -U postgres -d ecommercedb
```

If you don't specify `-File`, it picks the newest `.sql` in `backups/`. The
restore dance:

1. Connect to the `postgres` admin DB (you can't drop the DB you're connected to).
2. Drop and recreate `ecommercedb` — clean slate.
3. Pipe the dump file into `psql`, which replays the `CREATE TABLE`/`INSERT`
   statements.

`Get-Content -Raw` reads the whole file as a single string (vs. line-by-line)
so multi-line SQL statements stay intact.

### `psql.ps1` and `logs.ps1`

```powershell
# psql.ps1
docker compose exec db psql -U postgres -d ecommercedb

# logs.ps1
param([string]$Service = "")
if ($Service) { docker compose logs -f --tail=100 $Service }
else          { docker compose logs -f --tail=50 }
```

Convenience wrappers. `psql.ps1` drops you into an interactive shell (no `-T`
because we *want* a TTY). `logs.ps1` tails — pass a service name to scope.

## 8. `.gitignore` — the `backups/` trick

```
.env
backups/*
!backups/.gitkeep
```

The interesting one is the `backups/` rule:

```
backups/*           ← ignore everything inside backups/
!backups/.gitkeep   ← ...except this file
```

This pattern lets the **directory** stay tracked (so `git clone` creates it
for you) while the **contents** stay out of git. `.gitkeep` is a zero-byte
placeholder — the convention for "I want this directory tracked but I don't
have a file to put in it yet."

Your `pg_dump` output can be hundreds of MB and contain real data, so it
must never accidentally land in git.

## 9. Common operations

**Reseed from scratch** (most common during development):

```powershell
.\scripts\reset.ps1 -Force
```

**Run an ad-hoc query**:

```powershell
.\scripts\psql.ps1
ecommercedb=# select count(*) from "Orders";
ecommercedb=# \q
```

**Inspect through pgAdmin**: <http://localhost:5050> → expand
`ecommerce (compose)` → enter password → `Databases` → `ecommercedb`.

**Take a snapshot before a destructive change**:

```powershell
.\scripts\backup.ps1
# do the dangerous thing...
.\scripts\restore.ps1   # rolls back to the latest snapshot
```

## 10. Troubleshooting

| Symptom | Likely cause / fix |
| --- | --- |
| `up.ps1` hangs at "Waiting for Postgres to be healthy..." | Check `docker compose logs db`. Usually a stale volume from a different password — `.\scripts\down.ps1 -Wipe` and try again. |
| `bind: address already in use` on `:5432` | Another Postgres (Java/Go embedded compose, local install, etc.) is bound. Stop it, or set `POSTGRES_HOST_PORT=5433` in `.env`. |
| pgAdmin shows "could not connect" | Inside compose, pgAdmin reaches Postgres at hostname `db`, not `localhost`. Use the **ecommerce (compose)** server entry (already pre-loaded). |
| Backend says `pq: password authentication failed` | The `@` in the password must be URL-encoded as `%40` inside `DB_URL`. |
| `init/*.sql` didn't run | Postgres only runs init scripts when the volume is empty. Use `.\scripts\reset.ps1` to force a reseed. |

## 11. What's intentionally **not** here

- **Migrations** (Flyway / golang-migrate / Atlas). The init scripts only run
  on first boot. After that, schema changes need a real migration tool. Left
  out because it'd be a guess at the project's preference, and it's
  straightforward to add later.
- **Connection pooling proxy** (PgBouncer / Pgpool). Not needed for development.
- **Replication / HA**. Single-node Postgres. Production is a different
  conversation.
- **Secrets management**. Plaintext password in `.env`. Production uses Docker
  secrets, Vault, AWS Secrets Manager, etc.

These are all reasonable next steps if/when this outgrows dev.

## 12. Architecture notes

- **Single source of truth**: when the schema changes, edit
  [`init/01_schema.sql`](init/01_schema.sql) here. The two service `sql/`
  folders are kept as fallbacks but `postgres-db/init/` is the canonical copy.
- **Backups stay local**: `backups/*` is gitignored. Keep a periodic offsite
  copy if this DB grows beyond seed data.
- **Auto-init runs once**: Postgres' `docker-entrypoint-initdb.d` only fires
  when the data volume is empty. After that, schema changes need migrations
  (apply via `.\scripts\psql.ps1` or pgAdmin).
