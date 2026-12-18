#!/usr/bin/env bash
# Create a GCE VM that runs the n8n + Postgres stack on first boot.
#
# Prereqs:
#   - gcloud installed and authenticated (gcloud auth login)
#   - a project with billing enabled
#
# Usage:
#   PROJECT_ID=my-project ./deploy/gce/create-vm.sh
#
# Optional env:
#   ZONE=europe-west1-b  INSTANCE=n8n-vm  MACHINE=e2-small
#   SOURCE_RANGE=1.2.3.4/32   (defaults to your current public IP)
#   STATIC_IP=1               (reserve a static external IP)
set -euo pipefail

: "${PROJECT_ID:?Set PROJECT_ID, e.g. PROJECT_ID=my-project ./deploy/gce/create-vm.sh}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZONE="${ZONE:-europe-west1-b}"
INSTANCE="${INSTANCE:-n8n-vm}"
MACHINE="${MACHINE:-e2-small}"
DISK_SIZE="${DISK_SIZE:-30GB}"

if [[ -z "${SOURCE_RANGE:-}" ]]; then
  # Prefer IPv4 (works even if your ISP hands out IPv6 first)
  MY_IP="$(curl -4 -fsS --max-time 10 https://api.ipify.org 2>/dev/null \
        || curl -4 -fsS --max-time 10 https://ifconfig.me 2>/dev/null \
        || true)"
  if [[ "$MY_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    SOURCE_RANGE="$MY_IP/32"
  elif [[ "$MY_IP" == *:* ]]; then
    SOURCE_RANGE="$MY_IP/128"
  else
    echo "WARNING: could not detect your IP; opening 5678 to 0.0.0.0/0 is unsafe." >&2
    echo "Set SOURCE_RANGE=<your-ip>/32 explicitly." >&2
    SOURCE_RANGE="0.0.0.0/0"
  fi
fi

echo "Project:      $PROJECT_ID"
echo "Zone:         $ZONE"
echo "Instance:     $INSTANCE ($MACHINE, $DISK_SIZE)"
echo "n8n firewall: tcp:5678 from $SOURCE_RANGE"
echo

gcloud config set project "$PROJECT_ID" >/dev/null
gcloud services enable compute.googleapis.com

# Firewall: only n8n's port, only from your IP. SSH (22) is handled by the
# default VPC rules; tighten that separately if you want.
if ! gcloud compute firewall-rules describe allow-n8n >/dev/null 2>&1; then
  gcloud compute firewall-rules create allow-n8n \
    --allow tcp:5678 \
    --source-ranges "$SOURCE_RANGE" \
    --target-tags n8n \
    --description "n8n web UI (restrict to your IP)"
else
  echo "Firewall rule 'allow-n8n' already exists."
fi

if [[ "${STATIC_IP:-0}" == "1" ]]; then
  gcloud compute addresses create "$INSTANCE-ip" --region "${ZONE%-*}" >/dev/null 2>&1 || true
  ADDRESS_FLAG=(--address "$(gcloud compute addresses describe "$INSTANCE-ip" --region "${ZONE%-*}" --format='get(address)')")
else
  ADDRESS_FLAG=()
fi

gcloud compute instances create "$INSTANCE" \
  --zone "$ZONE" \
  --machine-type "$MACHINE" \
  --image-family ubuntu-2404-lts-amd64 \
  --image-project ubuntu-os-cloud \
  --boot-disk-size "$DISK_SIZE" \
  --boot-disk-type pd-balanced \
  --tags n8n \
  --metadata-from-file startup-script="$HERE/startup.sh" \
  ${ADDRESS_FLAG[@]+"${ADDRESS_FLAG[@]}"}

IP="$(gcloud compute instances describe "$INSTANCE" --zone "$ZONE" \
  --format='get(networkInterfaces[0].accessConfigs[0].natIP)')"

cat <<EOF

VM created: $INSTANCE
n8n will be ready in ~2-3 minutes:
  http://$IP:5678

Watch first-boot progress:
  gcloud compute ssh $INSTANCE --zone $ZONE --command 'sudo tail -f /var/log/n8n-startup.log'

Stop the VM when unused (disk persists):
  gcloud compute instances stop $INSTANCE --zone $ZONE
Start it again:
  gcloud compute instances start $INSTANCE --zone $ZONE
EOF
