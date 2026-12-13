# n8n + PostgreSQL in Docker

Run **n8n** locally with **PostgreSQL 16** as its database — everything in Docker,
nothing in the cloud.

- n8n → <http://localhost:5678>
- PostgreSQL → `localhost:5432` (user/db/password: `n8n` / `n8n` / `n8n`)

n8n stores workflows, users, credentials and executions in Postgres (not SQLite).

---

## Requirements

- [Docker Desktop](https://www.docker.com/products/docker-desktop/) installed and **running**
- Docker Compose **v2** (`docker compose version` — note the space, not `docker-compose`)
- Ports **5432** and **5678** free on your machine

Check Docker is ready:

```bash
docker version
docker compose version
```

---

## Quick start (5 steps)

### 1. Clone the repo

```bash
git clone https://github.com/usman7331/n8n_postgres_docker.git
cd n8n_postgres_docker
```

### 2. Create your `.env` file

```bash
cp .env.example .env
```

### 3. Generate an encryption key

```bash
openssl rand -hex 24
```

Open `.env` and paste the output as the value of `N8N_ENCRYPTION_KEY`.
Your `.env` should look like this (key will differ):

```dotenv
POSTGRES_USER=n8n
POSTGRES_PASSWORD=n8n
POSTGRES_DB=n8n

N8N_ENCRYPTION_KEY=1a2b3c4d5e6f7a8b9c0d1e2f3a4b5c6d7e8f9a0b1c2d3e4f

TZ=Europe/Rome
```

> ⚠️ Keep this key safe and **never change it** after first start — it encrypts
> your saved n8n credentials. Losing/changing it makes them unreadable.

### 4. Start the stack

```bash
docker compose up -d
```

### 5. Open n8n

Go to **<http://localhost:5678>** and create your owner account
(any local email + a password of 8+ characters).

That's it. 🎉

---

## Verify it works

```bash
# Both containers Up, postgres healthy
docker compose ps

# n8n finished booting
docker compose logs n8n | grep -i "editor is now accessible"

# PostgreSQL is reachable
docker compose exec postgres psql -U n8n -d n8n -c "SELECT version();"

# n8n's tables exist in Postgres
docker compose exec postgres psql -U n8n -d n8n -c "\dt"
```

### Prove n8n can query Postgres

1. In n8n: **Credentials → Add credential → Postgres**
2. Use these values:

   | Field | Value |
   |---|---|
   | Host | `postgres` ← the service name, **not** `localhost` |
   | Database | `n8n` |
   | User | `n8n` |
   | Password | `n8n` |
   | Port | `5432` |
   | SSL | disabled |

3. Click **Test connection** → must say **"Connection successful"**
4. In a workflow add a **Postgres** node → **Execute Query** →
   `SELECT NOW() AS t;` → **Execute**. A row must appear.

> Why `postgres` and not `localhost`? Inside Docker, `localhost` means the n8n
> container itself. Containers find each other by service name.

---

## Everyday commands

```bash
docker compose up -d        # start (or apply changes)
docker compose stop         # stop containers, KEEP data
docker compose start        # start stopped containers
docker compose ps           # status
docker compose logs -f n8n  # follow n8n logs
docker compose restart n8n  # restart only n8n
```

## Reset from zero (deletes ALL data)

```bash
docker compose down -v      # stop + delete volumes (Postgres data, n8n data)
docker compose up -d        # fresh start
```

> ❗ `down -v` permanently deletes your workflows, users, and credentials.
> Do not run it unless you really want a clean slate.

---

## Troubleshooting

### `Bind for 0.0.0.0:5432 failed: port is already allocated`

Something else already uses port 5432. Find it:

```bash
lsof -nP -iTCP:5432 -sTCP:LISTEN
```

Common culprits: another Docker stack, or a local PostgreSQL
(Homebrew `postgresql@16`, Postgres.app).

Free the port:

```bash
# another Docker container publishing 5432
docker stop <container-name>

# Homebrew PostgreSQL
brew services stop postgresql@16

# Postgres.app → quit it from the menu bar
```

Then start again:

```bash
docker compose up -d
```

### `Bind for 0.0.0.0:5678 failed: port is already allocated`

Another app (often another n8n) is on 5678:

```bash
lsof -nP -iTCP:5678 -sTCP:LISTEN
```

Stop that container/app, then `docker compose up -d`.

### `localhost:5678` doesn't load

```bash
docker compose ps           # is n8n "Up"?
docker compose up -d        # start it if stopped
docker compose logs n8n --tail 50
curl -I http://localhost:5678
```

Use `http://` (not `https://`) and try `http://127.0.0.1:5678`.

### Postgres container is `(health: starting)`

Wait ~10 seconds, then run `docker compose ps` again.

### n8n credential test fails

- Host must be exactly `postgres` (lowercase, no `http://`, no spaces)
- Database/user/password: `n8n`
- SSL: disabled

---

## Data, backups & security

- Data lives in Docker volumes:
  - `n8n_postgres_docker_postgres_data`
  - `n8n_postgres_docker_n8n_data`
- **`.env` holds your password and encryption key — it is gitignored. Never commit it.**
- Only `.env.example` (with placeholders) belongs in git.
- `N8N_ENCRYPTION_KEY` must stay stable. Changing it breaks saved credentials.
- Only one service can use port 5432 at a time; stop other Postgres instances
  before starting this stack.

### Simple database backup

```bash
docker compose exec postgres pg_dump -U n8n -d n8n > backup.sql
```

Restore:

```bash
cat backup.sql | docker compose exec -T postgres psql -U n8n -d n8n
```

---

## Automation: auto-start, backups, auto-update

### Auto-start

- Both containers use `restart: unless-stopped`, so they come back after a crash.
- Enable **Docker Desktop → Settings → General → Start Docker Desktop when you sign in**
  so the stack returns after a reboot.

### Backups

```bash
./scripts/backup.sh      # or: make backup
```

Creates in `./backups/`:

- `n8n-<timestamp>.sql.gz` — the Postgres dump
- `env-<timestamp>.env` — a copy of `.env` (the encryption key is required to
  decrypt credentials stored in the dump)

Both are gitignored. The last 10 copies are kept (`BACKUP_KEEP=10`).
Restore with:

```bash
gunzip -c backups/n8n-<timestamp>.sql.gz | \
  docker compose exec -T postgres psql -U n8n -d n8n
```

### Auto-update n8n every 15 days

n8n never updates itself in Docker. `scripts/update-if-due.sh` does:

1. Runs **daily** (via launchd), but only acts if **15 days** have passed
   (`UPDATE_INTERVAL_DAYS`).
2. Takes a backup.
3. Pulls the newest n8n image.
4. Recreates only n8n (Postgres is untouched).
5. Waits for `http://localhost:5678/healthz`.
6. On failure, **rolls back** to the previous image and shows a notification.

Install the daily check:

```bash
./scripts/install-launchd.sh    # or: make install-autoupdate
```

It installs `~/Library/LaunchAgents/com.local.n8n.autoupdate.plist` (daily 03:00)
and logs to `./logs/`. Docker Desktop must be running at that time; otherwise the
check is skipped until the next day.

Manual use:

```bash
make update         # apply only if 15 days passed
make update-force   # update now
make status         # last check + recent backups
make uninstall-autoupdate
```

> **Postgres is not auto-updated** on purpose. `postgres:16-alpine` stays on
> major 16; bump it manually and take a backup first.

> **Rollback tag:** a failed update leaves the previous image tagged
> `docker.n8n.io/n8nio/n8n:rollback`. To pin it deliberately, run:
> `docker compose -f docker-compose.yml -f scripts/rollback.override.yml up -d n8n`

## Deploy to Google Cloud

To run this 24/7 on a VM instead of your Mac, see
[`deploy/gce/README.md`](deploy/gce/README.md) — a from-zero guide
(Google Cloud account → VM → n8n → HTTPS) plus scripts that provision the VM,
install Docker, and set up daily backups and 15-day updates.

## Project structure

```
n8n_postgres_docker/
├── docker-compose.yml          # Postgres + n8n services, ports, volumes, healthcheck
├── .env                        # your secrets (gitignored, from .env.example)
├── .env.example                # template with placeholder values
├── .gitignore                  # keeps .env, backups, logs, state out of git
├── Makefile                    # short commands: up, backup, update, ...
├── scripts/
│   ├── backup.sh               # pg_dump + .env copy, keeps last 10
│   ├── update-if-due.sh        # 15-day gated update with health check + rollback
│   ├── rollback.override.yml   # pins n8n to the rollback tag
│   ├── install-launchd.sh      # install the daily launchd check
│   └── uninstall-launchd.sh    # remove it
└── README.md                   # this file
```

## Defaults at a glance

| Item | Value |
|---|---|
| n8n URL | <http://localhost:5678> |
| Postgres host (from n8n) | `postgres` |
| Postgres host (from your Mac) | `localhost` |
| Postgres port | `5432` |
| Database / User / Password | `n8n` / `n8n` / `n8n` |
| Timezone | `Europe/Rome` (change `TZ` in `.env`) |
| Images | `postgres:16-alpine`, `docker.n8n.io/n8nio/n8n` |
