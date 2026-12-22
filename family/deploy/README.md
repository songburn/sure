# Deploying the family budget on the Synology NAS

The fork's own image (`ghcr.io/songburn/sure`), reachable on your own domain through an existing
Cloudflare Tunnel and Cloudflare Access. New versions arrive by themselves, see
[Updating](#updating).

Real names stay out of this public repo. Below, `budget.example.com` stands for your domain,
`<folder>` for the compose folder on the NAS (e.g. under `/volume1/docker/`) and `<nas>` for its
SSH address; the real values live only in `.env` on the NAS.

## What runs

| Service | Image | Memory limit | Notes |
| --- | --- | --- | --- |
| `web` | `ghcr.io/songburn/sure` | 768 MB | Puma 1×3, published on `127.0.0.1:8791` only |
| `worker` | same | 768 MB | Sidekiq, 2 threads + 1 idle AI thread |
| `db` | `postgres:18` | 512 MB | `shared_buffers=128MB`, 40 connections |
| `redis` | `redis:7-alpine` | 128 MB | `maxmemory 96mb`, `noeviction` |
| `backup` | same as web | 256 MB | profile `backup`, daily `sure-backup` to `./backups` |
| `backup-offsite` | `rclone/rclone:1.71` | 128 MB | profile `backup`, hourly encrypted copy to Cloudflare R2 |

Expected steady state is about 1 GB in total. Data lives in Docker named volumes
(`family-budget_postgres-data`, `family-budget_app-storage`, `family-budget_redis-data`);
backups go to `./backups` in the compose folder.

## 1. Files on the NAS

Folder: `<folder>`, holding `compose.yml` (from this folder), `.env`, `backups/` and later `repo/`,
the clone that updates come from.

From the Mac, in the repo folder (Synology needs the legacy protocol, hence `-O`):

```bash
ssh <nas> 'mkdir -p <folder>/backups'
scp -O family/deploy/compose.yml <nas>:<folder>/compose.yml
```

Then on the NAS, create `.env` with fresh secrets (readable only by you):

```bash
cd <folder>
umask 077
{
  echo "SECRET_KEY_BASE=$(openssl rand -hex 64)"
  echo "POSTGRES_PASSWORD=$(openssl rand -hex 24)"
  echo "PORT=8791"
  echo "ONBOARDING_STATE=open"
  echo "APP_DOMAIN=budget.example.com"
  echo "ALLOWED_HOSTS=budget.example.com,localhost"
  echo "ALLOWED_ORIGINS=https://budget.example.com"
} > .env
```

Other settings have defaults in `compose.yml`; `.env.example` lists what can be overridden.
Keep a copy of `.env` somewhere safe (a password manager): without `SECRET_KEY_BASE` a backup
cannot be restored.

## 2. Start

```bash
cd <folder>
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
   your subdomain and domain, service `HTTP` `localhost:8791`.
2. **Access application.** Access → Applications → Add → Self-hosted:
   domain `budget.example.com`, session duration 1 month (the home-screen PWA re-authenticates
   less often), policy **Allow** with both family emails.
3. **Later, for the Shortcut (feature 4):** create a service token and add a second policy with
   action **Service Auth** that includes it. Nothing to do now.

Cloudflare does not cache HTML by default; if a page ever looks stale after an update, purge
the cache for `budget.example.com`.

## 4. First run in the browser

1. Open `https://budget.example.com`, pass Access, **Create account**. The first user becomes
   the instance super admin.
2. Settings → Preferences: language **Русский**, currency **PLN**, date format `DD.MM.YYYY`,
   turn **off** «investment contributions count as spending».
3. Add the main account: a manual cash/checking account «Семья» in PLN.
4. Invite the second family member (Settings → Profile, household members). Without SMTP no email is sent: copy
   the invitation link and send it yourself. After they join, share «Семья» with them as
   **full control** from the account's menu (otherwise she can tag and categorize but not add or
   delete transactions).
5. Settings → Self-Hosting → Onboarding: **Closed**.
6. iPhone: open the site in Safari → Share → **Add to Home Screen**.

### Phone notifications

Reminders before a payment (Bills → a bill → «Remind me») need a key pair. Once, in the NAS folder
that holds `.env`; the keys go straight into the file and are not shown:

```bash
sudo docker compose exec -T web bundle exec ruby -rweb-push -e 'k = WebPush.generate_key; puts "", "WEB_PUSH_VAPID_PUBLIC_KEY=#{k.public_key}", "WEB_PUSH_VAPID_PRIVATE_KEY=#{k.private_key}"' | sudo tee -a .env > /dev/null
```

The next automatic update picks the keys up (or `sudo docker compose up -d`). Then on each phone, in
the app opened from the home screen: Settings → Preferences → turn on the preview features →
Browser notifications → **Enable this device** → **Test this device**.

## Backups

Two layers:

- **On the NAS** (`bin/sure-backup`, daily at 03:30, 7 days): a consistent database dump plus
  uploaded files, `.env` and `compose.yml`, with a `restore.sh`, in
  `./backups/<version>/<timestamp>-<trigger>/`. A live Postgres volume cannot be copied safely as
  files, so this dump is the unit everything else copies; it is also the quick undo after a bad
  update or an accidental deletion. It does not survive the loss of the NAS.
- **Off the NAS** (`backup-offsite`, hourly): the same folder copied to Cloudflare R2 through
  rclone crypt, so R2 stores only encrypted names and contents; kept 30 days. The data is tens of
  megabytes, well inside R2's free 10 GB.

### One-time R2 setup (Cloudflare dashboard)

1. R2 → enable R2 (Cloudflare asks for a payment method even for the free tier) →
   **Create bucket** `family-budget-backups`.
2. R2 → **Manage API tokens** → Create token: permission **Object Read & Write**, limited to
   that bucket. Note the Access Key ID, Secret Access Key and the S3 endpoint
   `https://<account-id>.r2.cloudflarestorage.com`.

### Add the R2 settings to `.env` on the NAS

Enter the three values with `read`, so the secret never lands in shell history. Paste each
`read` line on its own and answer its prompt before pasting the next: pasted together, `read`
takes the following lines as its answers. The account ID is the part of the S3 endpoint before
`.r2.cloudflarestorage.com` (use the default endpoint unless the bucket has a jurisdiction).

```bash
cd <folder>
read -rp 'Account ID: ' R2ACC
```

```bash
read -rp 'Access Key ID: ' R2KID
```

```bash
read -rsp 'Secret Access Key: ' R2SEC; echo
```

Then, as one block:

```bash
umask 077
obscure() { sudo docker run --rm rclone/rclone:1.71 obscure "$(openssl rand -hex 24)"; }
{
  echo "R2_ENDPOINT=https://${R2ACC}.r2.cloudflarestorage.com"
  echo "R2_ACCESS_KEY_ID=${R2KID}"
  echo "R2_SECRET_ACCESS_KEY=${R2SEC}"
  echo "R2_CRYPT_PASSWORD=$(obscure)"
  echo "R2_CRYPT_SALT=$(obscure)"
} >> .env
unset R2ACC R2KID R2SEC
grep -c '^R2_' .env    # 5
```

Then store the whole `.env` in a password manager: `SECRET_KEY_BASE` and the two `R2_CRYPT_*`
values are the only way to read the R2 copy, and `.env` itself sits inside the encrypted backup.

### Run

```bash
sudo docker compose run --rm backup create                      # one dump now
sudo docker compose --profile backup up -d backup backup-offsite
sudo docker compose logs backup-offsite                         # "backup-offsite: copied at ..."
sudo docker compose run --rm --entrypoint rclone backup-offsite ls r2crypt:family-budget
sudo docker compose run --rm backup list
```

Restore from R2 onto a new machine: copy back with
`rclone copy r2crypt:family-budget ./backups` (same `.env`), then follow upstream
`docs/hosting/docker.md`, "Restore into a new folder or onto a new machine".

## Updating

A push to `main` runs the tests and builds `ghcr.io/songburn/sure:latest` for amd64
(`.github/workflows/family-image.yml`), tagged also with its version `<upstream tag>.<build>`
(e.g. `2026.12.9.14`) and `sha-<commit>`. `update.sh` brings it to the NAS: DSM Task Scheduler
runs it every 15 minutes as root. It

1. pulls the clone and copies a changed `compose.yml` to `<folder>` (never edit that copy);
2. pulls the image;
3. if something changed and no background job (import, sync) is running: makes a backup, replaces
   the containers and waits until the app answers. Without a backup it does not update.

The app is away for a minute or more while it restarts; an Apple Pay payment made in that moment
is not recorded. The log is `<folder>/update.log`; a failure ends with a non-zero exit code, so DSM
can e-mail about it.

### Setting it up

On the NAS, as the normal user (the fork is public, no key needed; only this folder of it is
checked out):

```bash
cd <folder>
git clone --depth 1 --filter=blob:none --sparse -c core.fileMode=false https://github.com/songburn/sure.git repo
git -C repo sparse-checkout set family/deploy
```

First run by hand:

```bash
sudo bash <folder>/repo/family/deploy/update.sh --now
```

Then DSM → Control Panel → Task Scheduler → Create → Scheduled Task → User-defined script: user
`root`, every day, every 15 minutes, e-mail only on abnormal termination, command

```
bash <folder>/repo/family/deploy/update.sh
```

If the pull says `unauthorized` or `denied`, the package is still private: GitHub → Packages →
`sure` → Package settings → Change visibility → Public.

### Rolling back

A newer version may have changed the database, so go back to the old image together with the
backup made right before the update.

1. Disable the task in DSM.
2. `sudo docker compose run --rm backup list`: pick the backup in the old version's folder.
3. Set `SURE_IMAGE=ghcr.io/songburn/sure:<old version>` in `.env`.
4. Stop the app, restore, start:

```bash
cd <folder>
sudo docker compose stop web worker
sudo docker compose run --rm backup restore <version/name>
sudo docker compose --profile backup up -d
```

Everything entered after that backup is lost. When a fixed version is out, empty `SURE_IMAGE` and
enable the task again.

## Correcting the history

A one-off command for a history imported from another app: it gathers past trips, then moves
transactions into the agreed categories and removes the emptied ones. What to do is in a private
JSON file, never in this repo; the format is described by the tests of `Family::HistoryCorrection`
(`test/models/family/history_correction_test.rb`). Amounts, dates and names of transactions do not
change: if any would, nothing is saved.

Copy the file to the NAS (`scp -O history.json <nas>:<folder>/`), then look at what would change.
This saves nothing:

```bash
cd <folder>
sudo docker compose run --rm -T --no-deps -e RAILS_LOG_LEVEL=warn web ./bin/rails family_history:preview < history.json | tee history-preview.txt
```

When the list is right, make a backup and carry it out:

```bash
sudo docker compose run --rm backup create
```

```bash
sudo docker compose run --rm -T --no-deps -e RAILS_LOG_LEVEL=warn web ./bin/rails family_history:apply < history.json
```

To undo it, restore that backup (see [Rolling back](#rolling-back)); everything entered since is lost.
