#!/usr/bin/env bash
# Check for a newer n8n image and update it, but only once every N days.
#
# Flow: due? -> backup -> pull -> recreate -> health check -> rollback on failure
#
# Usage:  ./scripts/update-if-due.sh
# Env:
#   UPDATE_INTERVAL_DAYS  days between updates (default 15)
#   FORCE=1               run now, ignore the interval
#   N8N_HEALTH_URL        default http://localhost:5678/healthz
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

set -a
# shellcheck disable=SC1091
source .env
set +a

DAYS="${UPDATE_INTERVAL_DAYS:-15}"
STATE_DIR="$ROOT/.state"
LAST="$STATE_DIR/last_run"
LOG_DIR="$ROOT/logs"
mkdir -p "$STATE_DIR" "$LOG_DIR"

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

# Docker Desktop must be running; otherwise skip quietly and try tomorrow.
if ! docker info >/dev/null 2>&1; then
  log "Docker is not running; skipping this check."
  exit 0
fi

now="$(date +%s)"
if [[ "${FORCE:-0}" != "1" && -f "$LAST" ]]; then
  last="$(cat "$LAST" 2>/dev/null || echo 0)"
  if (( now - last < DAYS * 86400 )); then
    remaining=$(( (DAYS * 86400 - (now - last)) / 86400 + 1 ))
    log "not due yet (~${remaining} day(s) left); skipping."
    exit 0
  fi
fi

log "update is due (every ${DAYS} days)."

if ! docker compose ps --status running --services 2>/dev/null | grep -qx n8n; then
  log "n8n is not running; skipping update."
  exit 0
fi

log "creating a backup first..."
if ! "$ROOT/scripts/backup.sh"; then
  log "backup failed; aborting update."
  exit 1
fi

PREV="$(docker inspect -f '{{.Image}}' n8n 2>/dev/null || true)"
if [[ -z "$PREV" ]]; then
  log "could not read the current n8n image; aborting."
  exit 1
fi

log "pulling the latest n8n image..."
docker compose pull n8n

NEW="$(docker image inspect -f '{{.Id}}' docker.n8n.io/n8nio/n8n:latest 2>/dev/null || true)"
if [[ "$PREV" == "$NEW" ]]; then
  log "already up to date. No restart needed."
  date +%s > "$LAST"
  exit 0
fi

log "updating n8n: ${PREV:7:12} -> ${NEW:7:12}"
docker compose up -d --no-deps --force-recreate n8n

health_ok() {
  local url="${N8N_HEALTH_URL:-http://localhost:5678/healthz}"
  local i
  for i in $(seq 1 60); do
    if curl -fsS --max-time 3 "$url" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

if health_ok; then
  log "update successful; n8n is healthy."
  date +%s > "$LAST"
  docker image prune -f >/dev/null 2>&1 || true
  exit 0
fi

log "health check FAILED after update. Rolling back to the previous image..."
docker tag "$PREV" docker.n8n.io/n8nio/n8n:rollback
docker compose -f docker-compose.yml -f scripts/rollback.override.yml \
  up -d --no-deps --force-recreate n8n

if health_ok; then
  log "rollback successful; n8n is healthy on the previous version."
else
  log "rollback ALSO failed. Manual attention required."
fi

osascript -e 'display notification "n8n auto-update failed; rolled back" with title "n8n"' \
  >/dev/null 2>&1 || true
exit 1
