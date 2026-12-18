#!/usr/bin/env bash
# First-boot script for a Google Compute Engine VM (Ubuntu 24.04).
# Installs Docker, clones this repo to /opt/n8n, generates .env, and starts
# the stack. Also installs daily backup + update timers.
#
# This file is attached to the VM by create-vm.sh as the startup script.
# Logs: /var/log/n8n-startup.log
set -euo pipefail
exec > /var/log/n8n-startup.log 2>&1
echo "=== n8n startup $(date -Is) ==="

# ---------- Docker ----------
apt-get update
apt-get install -y ca-certificates curl git
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

ARCH="$(dpkg --print-architecture)"
CODENAME="$(. /etc/os-release && echo "$VERSION_CODENAME")"
echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $CODENAME stable" \
  > /etc/apt/sources.list.d/docker.list

apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker

# ---------- App ----------
mkdir -p /opt/n8n
cd /opt/n8n
if [ ! -d .git ]; then
  git clone https://github.com/usman7331/n8n_postgres_docker.git .
fi

if [ ! -f .env ]; then
  DB_PASS="$(openssl rand -hex 16)"
  KEY="$(openssl rand -hex 24)"
  EXTERNAL_IP="$(curl -fsS -H 'Metadata-Flavor: Google' \
    http://metadata.google.internal/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip || echo '')"
  cat > .env <<EOF
POSTGRES_USER=n8n
POSTGRES_PASSWORD=$DB_PASS
POSTGRES_DB=n8n
N8N_ENCRYPTION_KEY=$KEY
TZ=Europe/Rome
N8N_HOST=${EXTERNAL_IP:-localhost}
N8N_PROTOCOL=http
N8N_EDITOR_BASE_URL=http://${EXTERNAL_IP:-localhost}:5678
WEBHOOK_URL=http://${EXTERNAL_IP:-localhost}:5678/
EOF
  chmod 600 .env
  echo "generated .env (keep this file; backup it securely)"
fi

docker compose up -d

# Let the default login user (UID 1000) manage the stack without sudo
APP_USER="$(getent passwd 1000 | cut -d: -f1 || true)"
if [ -n "${APP_USER:-}" ]; then
  chown -R "$APP_USER":"$APP_USER" /opt/n8n
  usermod -aG docker "$APP_USER" || true
fi

# ---------- Daily backup + 15-day update timers ----------
install -m 0644 deploy/gce/n8n-backup.service /etc/systemd/system/
install -m 0644 deploy/gce/n8n-backup.timer   /etc/systemd/system/
install -m 0644 deploy/gce/n8n-update.service /etc/systemd/system/
install -m 0644 deploy/gce/n8n-update.timer   /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now n8n-backup.timer n8n-update.timer

echo "=== n8n startup complete $(date -Is) ==="
