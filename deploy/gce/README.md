# Deploy n8n to Google Cloud (Compute Engine) — from zero

This guide takes you from **no Google Cloud account** to a running n8n at
`http://<VM-IP>:5678`, then optionally HTTPS on your own domain.

The VM runs the same `docker-compose.yml` as your laptop, so everything you
learned locally still applies.

> **Cost:** a Google Cloud **free trial** gives you **$300 credit for 90 days**.
> An `e2-small` VM + 30 GB disk is roughly **$13–18/month** after that. Stop the
> VM when you're not using it to save money (the disk and data persist).

---

## 0. What you need

- A Google account
- A credit/debit card for billing verification (not charged during the trial)
- A domain name **only if** you want HTTPS on a nice hostname (optional to start)

---

## 1. Create the Google Cloud account

1. Go to <https://console.cloud.google.com/freetrial>
2. Sign in, accept the terms, add a billing method.
3. You'll get **$300 / 90 days** of credit.

## 2. Install and log in with `gcloud`

On your Mac:

```bash
brew install --cask google-cloud-sdk
gcloud auth login
```

Then create a project (project IDs must be globally unique — add a suffix):

```bash
gcloud projects create n8n-prod-2026 --name="n8n"
gcloud config set project n8n-prod-2026
```

Link billing (needed for Compute Engine). Find your billing account ID:

```bash
gcloud beta billing accounts list
```

Then:

```bash
gcloud beta billing projects link n8n-prod-2026 \
  --billing-account=XXXXXX-XXXXXX-XXXXXX
```

> You can do steps 1–2 in the web console instead, if you prefer clicking.

## 3. Create and start the VM (one command)

From this repo:

```bash
cd ~/Documents/n8n_postgres_docker
PROJECT_ID=n8n-prod-2026 ./deploy/gce/create-vm.sh
```

Useful options:

```bash
ZONE=europe-west1-b          # closest region to you
MACHINE=e2-small             # 2 vCPU / 2 GB — recommended minimum
INSTANCE=n8n-vm
STATIC_IP=1                  # keep the same IP across stop/start
```

What the script does:

1. Enables the Compute API.
2. Creates a firewall rule allowing **only port 5678**, **only from your current public IP**.
3. Creates an Ubuntu 24.04 VM.
4. On first boot, `deploy/gce/startup.sh` installs Docker, clones this repo to
   `/opt/n8n`, generates a `.env` with a **random DB password and encryption key**,
   starts the stack, and installs daily backup + update timers.

Wait ~2–3 minutes, then watch the first boot:

```bash
gcloud compute ssh n8n-vm --zone europe-west1-b \
  --command 'sudo tail -f /var/log/n8n-startup.log'
```

When you see `n8n startup complete`, open in your browser:

```
http://<VM-IP>:5678
```

Create your owner account. You're live.

> The firewall only allows your current IP. If your ISP changes it, update the rule:
> `gcloud compute firewall-rules update allow-n8n --source-ranges NEW_IP/32`

## 4. Add HTTPS with your own domain (recommended)

Without HTTPS your password travels in plain text, and n8n blocks login over
plain HTTP on a non-localhost address (secure-cookie warning).

**Quick option — no domain needed:** `sslip.io` maps `<your-ip>` to a hostname.

On your Mac, open the web ports:

```bash
gcloud compute firewall-rules create allow-web \
  --allow tcp:80,tcp:443 --target-tags n8n --source-ranges 0.0.0.0/0
```

On the VM:

```bash
gcloud compute ssh n8n-vm --zone europe-west1-b
cd /opt/n8n && sudo git pull
sudo ./deploy/gce/enable-https.sh        # uses <VM-IP>.sslip.io
```

Open `https://<VM-IP>.sslip.io`. Then you can remove the raw port rule:
`gcloud compute firewall-rules delete allow-n8n` (run on your Mac).

**With your own domain:** point an A record at the VM IP first, then run
`sudo ./deploy/gce/enable-https.sh n8n.example.com` on the VM.

1. Point a DNS **A record** (e.g. `n8n.example.com`) at the VM's external IP:
   ```bash
   gcloud compute instances describe n8n-vm --zone europe-west1-b \
     --format='get(networkInterfaces[0].accessConfigs[0].natIP)'
   ```
2. Allow web ports:
   ```bash
   gcloud compute firewall-rules create allow-web \
     --allow tcp:80,tcp:443 --target-tags n8n --source-ranges 0.0.0.0/0
   ```
3. Install Caddy on the VM:
   ```bash
   gcloud compute ssh n8n-vm --zone europe-west1-b
   sudo apt install -y caddy
   sudo cp /opt/n8n/deploy/gce/Caddyfile.example /etc/caddy/Caddyfile
   sudo nano /etc/caddy/Caddyfile     # replace n8n.example.com
   sudo systemctl reload caddy
   ```
4. Tell n8n its public URL:
   ```bash
   sudo nano /opt/n8n/.env
   ```
   Set:
   ```dotenv
   N8N_HOST=n8n.example.com
   N8N_PROTOCOL=https
   N8N_EDITOR_BASE_URL=https://n8n.example.com
   WEBHOOK_URL=https://n8n.example.com/
   ```
   Then:
   ```bash
   cd /opt/n8n && docker compose up -d
   ```

Caddy gets a free Let's Encrypt certificate automatically.

## 5. Day-to-day management

SSH into the VM:

```bash
gcloud compute ssh n8n-vm --zone europe-west1-b
```

Common commands (inside `/opt/n8n`):

```bash
docker compose ps                 # status
docker compose logs -f n8n        # logs
docker compose restart n8n
sudo /opt/n8n/scripts/backup.sh   # backup now
```

Check timers:

```bash
systemctl list-timers 'n8n-*'
journalctl -u n8n-update -n 50 --no-pager
```

- **Backup timer** → daily, writes to `/opt/n8n/backups/` (last 10 kept).
- **Update timer** → daily check, actually updates n8n only every **15 days**, with
  health check and automatic rollback.

## 6. Save money

```bash
# stop (disk + data persist, you stop paying for CPU/RAM)
gcloud compute instances stop n8n-vm --zone europe-west1-b

# start again
gcloud compute instances start n8n-vm --zone europe-west1-b
```

⚠️ Without a static IP, the external IP can change after stop/start. Use
`STATIC_IP=1` when creating the VM, or reserve one later.

## 7. Backups beyond the VM

The daily dump lives on the same disk, so also snapshot the disk:

```bash
gcloud compute disks snapshot n8n-vm \
  --zone europe-west1-b \
  --snapshot-names="n8n-$(date +%F)"
```

Or set up a snapshot schedule in the console (Compute Engine → Snapshots).

Download a backup to your Mac:

```bash
gcloud compute scp n8n-vm:/opt/n8n/backups/n8n-YYYYMMDD-HHMMSS.sql.gz . \
  --zone europe-west1-b
```

**Keep `/opt/n8n/.env`** — the `N8N_ENCRYPTION_KEY` inside is required to decrypt
credentials in any database dump.

## 8. Security checklist

- [ ] Postgres is **not** exposed to the internet — the compose file binds it to `127.0.0.1`
- [ ] Firewall allows 5678 (or 80/443) only; never 5432
- [ ] `.env` is `chmod 600` (the startup script does this)
- [ ] HTTPS enabled with a real certificate
- [ ] Daily backups + periodic disk snapshots
- [ ] `N8N_ENCRYPTION_KEY` backed up securely, never in git
- [ ] Consider Cloudflare Access / VPN instead of a public login page

## 9. Troubleshooting

| Problem | Check |
|---|---|
| Page won't load | Is the VM running? Is your IP still allowed by `allow-n8n`? |
| Startup seems stuck | `sudo tail -100 /var/log/n8n-startup.log` |
| Container unhealthy | `cd /opt/n8n && docker compose logs postgres --tail 50` |
| Forgot URL config | Check `N8N_HOST`, `N8N_EDITOR_BASE_URL`, `WEBHOOK_URL` in `.env`, then `docker compose up -d` |
| Update didn't run | `systemctl list-timers 'n8n-*'` and `journalctl -u n8n-update` |
