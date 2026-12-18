#!/usr/bin/env bash
# Enable HTTPS on the n8n VM with Caddy + Let's Encrypt.
#
# Run ON THE VM as root:
#   sudo /opt/n8n/deploy/gce/enable-https.sh                 # uses <VM-IP>.sslip.io
#   sudo /opt/n8n/deploy/gce/enable-https.sh n8n.example.com # uses your own domain
#
# Prereqs:
#   - Firewall allows tcp:80 and tcp:443 to the VM (tag n8n)
#   - For a custom domain: its DNS A record points at the VM's IP
set -euo pipefail

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  echo "Run with sudo: sudo $0 [hostname]" >&2
  exit 1
fi

cd /opt/n8n

IP="$(curl -fsS -H 'Metadata-Flavor: Google' \
  http://metadata.google.internal/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip)"
HOST="${1:-${IP}.sslip.io}"

echo "Configuring HTTPS for: $HOST"

# ---------- Caddy ----------
apt-get update -qq
apt-get install -y -qq caddy

cat > /etc/caddy/Caddyfile <<EOF
$HOST {
	reverse_proxy 127.0.0.1:5678
}
EOF

systemctl enable --now caddy
systemctl reload caddy 2>/dev/null || systemctl restart caddy

# ---------- Point n8n at the HTTPS URL ----------
set_env() {
  local key="$1" val="$2"
  if grep -q "^${key}=" .env; then
    sed -i "s|^${key}=.*|${key}=${val}|" .env
  else
    echo "${key}=${val}" >> .env
  fi
}

set_env N8N_HOST "$HOST"
set_env N8N_PROTOCOL "https"
set_env N8N_EDITOR_BASE_URL "https://$HOST"
set_env WEBHOOK_URL "https://$HOST/"

docker compose up -d

echo
echo "Done. Caddy may take 15-30 seconds to obtain the certificate."
echo "Open:  https://$HOST"
echo "Logs:  journalctl -u caddy -n 30 --no-pager"
