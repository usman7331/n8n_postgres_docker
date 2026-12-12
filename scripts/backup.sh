#!/usr/bin/env bash
# Back up the n8n Postgres database (and the .env file that holds the
# encryption key) into ./backups, keeping the last N copies.
#
# Usage:  ./scripts/backup.sh
# Env:    BACKUP_DIR (default ./backups), BACKUP_KEEP (default 10)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ ! -f .env ]]; then
  echo "ERROR: .env not found in $ROOT" >&2
  exit 1
fi

set -a
# shellcheck disable=SC1091
source .env
set +a

BACKUP_DIR="${BACKUP_DIR:-$ROOT/backups}"
KEEP="${BACKUP_KEEP:-10}"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR" 2>/dev/null || true

ts="$(date +%Y%m%d-%H%M%S)"
dump="$BACKUP_DIR/n8n-$ts.sql.gz"

echo "[backup] dumping database '$POSTGRES_DB' ..."
docker compose exec -T postgres \
  pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner --clean --if-exists \
  | gzip > "$dump"
chmod 600 "$dump"

# The DB dump alone is not enough: credentials are encrypted with the key in .env
envcopy="$BACKUP_DIR/env-$ts.env"
cp .env "$envcopy"
chmod 600 "$envcopy"

echo "[backup] wrote $dump"
echo "[backup] wrote $envcopy"

# Keep only the newest $KEEP database dumps (BSD/macOS-safe, no xargs -r)
ls -1t "$BACKUP_DIR"/n8n-*.sql.gz 2>/dev/null \
  | sed -n "$((KEEP + 1)),\$p" \
  | while IFS= read -r f; do rm -f "$f"; done

# Keep only the newest $KEEP env copies
ls -1t "$BACKUP_DIR"/env-*.env 2>/dev/null \
  | sed -n "$((KEEP + 1)),\$p" \
  | while IFS= read -r f; do rm -f "$f"; done

echo "[backup] done (keeping last $KEEP)"
