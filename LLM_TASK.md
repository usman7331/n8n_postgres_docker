# LLM Task — Postgres + n8n in Docker (from zero to verified)

You are an AI agent. Your job: **stand up a working local stack of PostgreSQL 16 + n8n using Docker Compose**, in a single self-contained folder, and verify it end-to-end. Work from zero — create everything yourself.

---

## Objective (definition of done)

- One folder (default `~/Documents/n8n_postgres_docker`) containing the full stack.
- `docker compose up -d` starts two healthy containers: Postgres + n8n.
- n8n is reachable at http://localhost:5678 and stores its data in Postgres.
- You have proven n8n can query Postgres (a test query returns a row).
- Nothing outside this folder is modified.

---

## Environment assumptions

- macOS with Docker + Docker Compose v2 installed.
- Target folder: `~/Documents/n8n_postgres_docker` (create it; overwrite files if present).
- Ports **5432** and **5678** must be free. If another stack holds them, stop that stack first.
- **Do NOT touch unrelated containers** (e.g. any `cp-gateway`, `litellm`, `redis` project). Only manage your own compose project.

---

## Deliverables — exact structure

```
n8n_postgres_docker/
├── docker-compose.yml
├── .env                 # secrets, gitignored
├── .env.example
├── .gitignore
└── README.md
```

---

## File contents

### `docker-compose.yml`

```yaml
name: n8n_postgres_docker

services:
  postgres:
    image: postgres:16-alpine
    container_name: n8n-postgres
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
    ports:
      - "5432:5432"
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ${POSTGRES_USER} -d ${POSTGRES_DB}"]
      interval: 5s
      timeout: 5s
      retries: 5

  n8n:
    image: docker.n8n.io/n8nio/n8n
    container_name: n8n
    restart: unless-stopped
    depends_on:
      postgres:
        condition: service_healthy
    environment:
      DB_TYPE: postgresdb
      DB_POSTGRESDB_HOST: postgres
      DB_POSTGRESDB_PORT: 5432
      DB_POSTGRESDB_DATABASE: ${POSTGRES_DB}
      DB_POSTGRESDB_USER: ${POSTGRES_USER}
      DB_POSTGRESDB_PASSWORD: ${POSTGRES_PASSWORD}
      N8N_ENCRYPTION_KEY: ${N8N_ENCRYPTION_KEY}
      N8N_HOST: localhost
      N8N_PORT: 5678
      N8N_PROTOCOL: http
      N8N_EDITOR_BASE_URL: http://localhost:5678
      GENERIC_TIMEZONE: ${TZ}
      TZ: ${TZ}
    ports:
      - "5678:5678"
    volumes:
      - n8n_data:/home/node/.n8n

volumes:
  postgres_data:
  n8n_data:
```

### `.env` (generate a fresh key — do not reuse one from elsewhere)

```
POSTGRES_USER=n8n
POSTGRES_PASSWORD=n8n
POSTGRES_DB=n8n
N8N_ENCRYPTION_KEY=<output of: openssl rand -hex 24>
TZ=Europe/Rome
```

### `.env.example` — same keys, with placeholder values (`change-me`).

### `.gitignore`

```
.env
.DS_Store
```

### `README.md` — short: what it is, ports/credentials table, start/stop/reset commands, and the "host = `postgres`, not `localhost`" note.

---

## Execution steps (do these in order)

1. `mkdir -p ~/Documents/n8n_postgres_docker`
2. Write all files above.
3. Generate the key: `openssl rand -hex 24` → paste into `.env` as `N8N_ENCRYPTION_KEY`.
4. Validate: `docker compose config -q` (must print nothing / exit 0).
5. Start: `docker compose up -d`
6. Confirm: `docker compose ps` → both containers `Up`; postgres `healthy`.
7. Confirm n8n booted: `docker compose logs n8n | grep -i "editor is now accessible"` (retry for up to ~60s).
8. Confirm DB reachable:
   `docker compose exec postgres psql -U n8n -d n8n -c "SELECT version();"`
9. Open http://localhost:5678, create the owner account (any local email).
10. In n8n: **Credentials → Add → Postgres**, then use:

    | Field | Value |
    |---|---|
    | Host | `postgres` |
    | Database | `n8n` |
    | User | `n8n` |
    | Password | `n8n` |
    | Port | `5432` |
    | SSL | disabled |

    Click **Test connection** → must say "Connection successful".
11. In a workflow, add a **Postgres** node → **Execute Query** → `SELECT NOW() AS t;` → Execute. A row must appear.

---

## Guardrails & gotchas

- **`host = postgres`, never `localhost`** inside Docker. `localhost` means the container itself.
- **Keep `N8N_ENCRYPTION_KEY` stable.** Changing it breaks saved credentials. Never commit `.env`.
- **Ports 5432/5678 must be free** before `up`. If occupied, stop the conflicting stack (verify it is yours before `down -v`).
- **`docker compose down -v` deletes data.** Do not run it unless told to reset.
- Do not edit files outside the target folder.
- If a step fails, report the exact command + error output; do not guess.

---

## Reset from zero (only if asked)

```bash
cd ~/Documents/n8n_postgres_docker
docker compose down -v
docker compose up -d
```

---

## Report when done

State: folder path, `docker compose ps` output, confirmation the Postgres test query returned a row, and the n8n URL. Then stop.
