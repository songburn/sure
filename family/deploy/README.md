# Deploying the family budget on the Synology NAS

Phase 1: the stock upstream Sure image (`ghcr.io/we-promise/sure:2026.12.9`), reachable at
`https://budget.songburn.eu` through the existing Cloudflare Tunnel and Cloudflare Access.
The fork's own image replaces it once the first feature lands (see [`../PLAN.md`](../PLAN.md)).

## What runs

| Service | Image | Memory limit | Notes |
| --- | --- | --- | --- |
| `web` | `ghcr.io/we-promise/sure` | 768 MB | Puma 1×3, published on `127.0.0.1:8791` only |
| `worker` | same | 768 MB | Sidekiq, 2 threads + 1 idle AI thread |
| `db` | `postgres:18` | 512 MB | `shared_buffers=128MB`, 40 connections |
| `redis` | `redis:7-alpine` | 128 MB | `maxmemory 96mb`, `noeviction` |
| `backup` | same as web | 256 MB | optional profile, daily `sure-backup` |

Expected steady state is about 1 GB in total. Data lives in Docker named volumes
(`family-budget_postgres-data`, `family-budget_app-storage`, `family-budget_redis-data`);
backups go to `./backups` in the compose folder.

## 1. Files on the NAS

Folder: `/volume1/docker/family-budget`, holding `compose.yml` (from this folder) and `.env`.

From the Mac, in the repo folder (Synology needs the legacy protocol, hence `-O`):

```bash
ssh <nas> 'mkdir -p /volume1/docker/family-budget/backups'
scp -O family/deploy/compose.yml <nas>:/volume1/docker/family-budget/compose.yml
```

Then on the NAS, create `.env` with fresh secrets (readable only by you):

```bash
cd /volume1/docker/family-budget
umask 077
{
  echo "SECRET_KEY_BASE=$(openssl rand -hex 64)"
  echo "POSTGRES_PASSWORD=$(openssl rand -hex 24)"
  echo "SURE_IMAGE_TAG=2026.12.9"
  echo "PORT=8791"
  echo "ONBOARDING_STATE=open"
} > .env
```

Other settings have defaults in `compose.yml`; `.env.example` lists what can be overridden.
Keep a copy of `.env` somewhere safe (a password manager): without `SECRET_KEY_BASE` a backup
cannot be restored.

## 2. Start

```bash
cd /volume1/docker/family-budget
sudo docker compose pull
sudo docker compose up -d
sudo docker compose ps
sudo docker compose logs -f web    # wait for "Listening on http://0.0.0.0:3000", Ctrl+C
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8791/up   # 200
```

Database migrations run on start. Memory check: `sudo docker stats --no-stream`.

A 403 through the tunnel while `/up` answers 200 locally means the `Host` is not in
`ALLOWED_HOSTS`; a 502 from Cloudflare means the tunnel cannot reach `localhost:8791`.

## 3. Cloudflare

In the Zero Trust dashboard:

1. **Tunnel.** Networks → Tunnels → the existing tunnel → Public Hostname → Add:
   subdomain `budget`, domain `songburn.eu`, service `HTTP` `localhost:8791`.
2. **Access application.** Access → Applications → Add → Self-hosted:
   domain `budget.songburn.eu`, session duration 1 month (the home-screen PWA re-authenticates
   less often), policy **Allow** with both family emails.
3. **Later, for the Shortcut (feature 4):** create a service token and add a second policy with
   action **Service Auth** that includes it. Nothing to do now.

Cloudflare does not cache HTML by default; if a page ever looks stale after an update, purge
the cache for `budget.songburn.eu`.

## 4. First run in the browser

1. Open `https://budget.songburn.eu`, pass Access, **Create account**. The first user becomes
   the instance super admin.
2. Settings → Preferences: language **Русский**, currency **PLN**, date format `DD.MM.YYYY`,
   turn **off** «investment contributions count as spending».
3. Add the main account: a manual cash/checking account «Семья» in PLN.
4. Invite your wife (Settings → Profile, household members). Without SMTP no email is sent: copy
   the invitation link and send it yourself. After she joins, share «Семья» with her as
   **full control** from the account's menu (otherwise she can tag and categorize but not add or
   delete transactions).
5. Settings → Self-Hosting → Onboarding: **Closed**.
6. iPhone: open the site in Safari → Share → **Add to Home Screen**.

## Backups

Built in (`bin/sure-backup`): database dump, uploaded files, `.env` and `compose.yml`, plus a
`restore.sh`, into `./backups/<version>/<timestamp>-<trigger>/`.

```bash
sudo docker compose run --rm backup create          # one now
sudo docker compose --profile backup up -d backup   # daily at 03:30, keeps 14 days
sudo docker compose run --rm backup list
```

An off-site copy is still to be chosen (Hyper Backup of `/volume1/docker/family-budget/backups`,
or upstream's rclone service to Cloudflare R2 / Backblaze B2). Backups contain `.env`, so the
off-site target must be private and preferably encrypted.

## Updating

Only to a stable tag checked for this setup. Take a backup first:

```bash
cd /volume1/docker/family-budget
sudo docker compose run --rm backup create
# set SURE_IMAGE_TAG in .env to the new tag
sudo docker compose pull && sudo docker compose up -d
```

Rollback: `sudo docker compose run --rm backup restore latest` with the previous tag
(see upstream `docs/hosting/docker.md`, "Roll back an upgrade").
