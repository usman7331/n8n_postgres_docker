# n8n + Postgres (Docker)

A self-contained local stack: **PostgreSQL 16 + n8n**, running in Docker.
n8n stores everything in Postgres.

## What's inside

```
n8n_postgres_docker/
├── docker-compose.yml   # the two services
├── .env                 # your secrets (gitignored)
├── .env.example         # template
└── .gitignore
```

## Ports & access

| Service | URL / address | User / password |
|---|---|---|
| n8n | http://localhost:5678 | create your own owner account on first visit |
| Postgres | localhost:5432 | `n8n` / `n8n` (db `n8n`) |

## Start

```bash
cd ~/Documents/n8n_postgres_docker
docker compose up -d
docker compose ps          # both should be "Up"
```

Then open **http://localhost:5678** and create your owner account.

## Stop

```bash
docker compose down        # stop containers, keep data
```

## Reset from zero (delete ALL data)

```bash
docker compose down -v     # stops + deletes the volumes (Postgres data, n8n data)
docker compose up -d       # fresh start
```

## Connect n8n to Postgres (inside the UI)

When you add a **Postgres** credential in n8n, use these values:

| Field | Value |
|---|---|
| Host | `postgres`  ← the service name, **not** `localhost` |
| Database | `n8n` |
| User | `n8n` |
| Password | `n8n` |
| Port | `5432` |
| SSL | disabled |

> Why `postgres` and not `localhost`? Inside Docker, `localhost` means the
> n8n container itself. The containers find each other by service name.

## Inspect the database from your Mac

```bash
docker compose exec postgres psql -U n8n -d n8n
```

## Notes

- Data lives in Docker volumes: `n8n_postgres_docker_postgres_data` and
  `n8n_postgres_docker_n8n_data`.
- Keep `N8N_ENCRYPTION_KEY` in `.env` stable — changing it breaks saved credentials.
