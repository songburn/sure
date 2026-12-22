#!/bin/bash
# Update on the NAS (DSM Task Scheduler, user root, every 15 minutes): README, "Updating".
#
# Layout: <folder>/compose.yml, .env, backups/ and <folder>/repo, a clone of the fork that this
# script runs from.
#
#   1. git pull in the clone; a changed compose.yml is checked and copied to <folder>.
#   2. docker compose pull: a new image from GHCR (built by family-image.yml on a push to main).
#   3. With a new image or changed settings, and no background job running (import, sync):
#      back up, replace the containers, wait until the app answers. A running job makes the update
#      wait for the next run. No backup, no update: a new version may migrate the database.
#   4. The previous image is removed.
#
# By hand: sudo bash <folder>/repo/family/deploy/update.sh [--now]   (--now: do not wait for jobs)
# Exit code is non-zero on failure, so DSM can e-mail about it.
set -euo pipefail
export PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

# The whole script is read before it runs (it lives in a function), so `git pull` may replace it.
main() {
  local repo folder log now=no
  repo="$(cd "$(dirname "$0")/../.." && pwd)"
  folder="$(dirname "$repo")"
  log="$folder/update.log"
  [ "${1:-}" = --now ] && now=yes
  say() { echo "$(date '+%F %T') $*" | tee -a "$log"; }
  # GitHub and GHCR now and then refuse a request for a minute: three tries, 30 s and 90 s apart.
  retry() {
    local try pause
    for try in 1 2 3; do
      if "$@"; then return 0; fi
      [ "$try" = 3 ] && break
      pause=$(( try == 1 ? 30 : 90 ))
      say "failed (try $try of 3), again in $pause s: $*"
      sleep "$pause"
    done
    say "failed 3 times: $*"
    return 1
  }
  # The backup services are part of this setup, so their profile is always on.
  compose() { docker compose --profile backup "$@"; }

  cd "$folder"
  [ -f .env ] || { echo "no .env in $folder: is the clone at <folder>/repo?"; return 1; }
  exec 9>"$folder/.update.lock"
  if command -v flock >/dev/null && ! flock -n 9; then return 0; fi

  retry sudo -H -u "$(stat -c %U "$repo/.git")" git -C "$repo" pull --ff-only --quiet
  if ! cmp -s "$repo/family/deploy/compose.yml" compose.yml; then
    if ! docker compose --project-directory "$folder" -f "$repo/family/deploy/compose.yml" config -q; then
      say "the new compose.yml does not work with this .env; nothing changed"
      return 1
    fi
    [ -f compose.yml ] && cp compose.yml compose.yml.prev
    cp "$repo/family/deploy/compose.yml" compose.yml
    say "compose.yml updated (the old one is compose.yml.prev)"
  fi

  retry timeout 1200 docker compose pull --quiet web
  local image want have=none settings web
  image="$(sed -n 's/^SURE_IMAGE=//p' .env | tail -n 1)"
  want="$(docker image inspect -f '{{.Id}}' "${image:-ghcr.io/songburn/sure:latest}")"
  web="$(docker compose ps -aq web | head -n 1)"
  if [ -n "$web" ]; then have="$(docker inspect -f '{{.Image}}' "$web")"; fi
  # Only a checksum of the settings is stored: they contain the passwords.
  settings="$(compose config | sha256sum | cut -d ' ' -f 1)"
  if [ "$want" = "$have" ] && [ "$settings" = "$(cat .applied 2>/dev/null || true)" ]; then return 0; fi

  # Sidekiq keeps the number of jobs each worker process is running in Redis (database 1, REDIS_URL).
  busy() {
    local counts
    counts="$(docker compose exec -T redis sh -c \
      'for p in $(redis-cli -n 1 smembers processes); do redis-cli -n 1 hget "$p" busy; done' \
      </dev/null 2>/dev/null)" || return 1
    [[ "$counts" == *[1-9]* ]]
  }
  if [ "$now" = no ] && busy; then
    say "an update is ready, but a background job is running: it waits for the next run"
    return 0
  fi

  if [ "$have" != none ] && [ "$want" != "$have" ]; then
    # The backup names the image to restore with: the one the app still runs on. As a "scheduled"
    # backup it is pruned after BACKUP_KEEP_DAYS like the nightly ones.
    local running
    running="$(docker inspect -f '{{.Config.Image}}' "$web")"
    if ! docker compose run --rm -T -e "SURE_IMAGE_REPO=${running%:*}" backup create --scheduled </dev/null >>"$log" 2>&1; then
      say "the backup failed, so the app was not updated (details in $log)"
      return 1
    fi
  fi

  compose up -d --remove-orphans >>"$log" 2>&1 || { say "docker compose up failed (details in $log)"; return 1; }
  local address answered=no
  address="$(docker compose port web 3000)"
  for _ in $(seq 60); do
    if curl -fs -o /dev/null --max-time 5 "http://$address/up"; then answered=yes; break; fi
    sleep 10
  done
  if [ "$answered" = no ]; then
    say "the app does not answer 10 minutes after the update: see docker compose logs web, and README, \"Rolling back\""
    return 1
  fi

  echo "$settings" > .applied
  say "running $(docker image inspect -f '{{index .Config.Labels "org.opencontainers.image.version"}}' "$want")"
  if [ "$have" != none ] && [ "$have" != "$want" ]; then docker image rm "$have" >/dev/null 2>&1 || true; fi
  tail -n 2000 "$log" > "$log.tmp" && mv "$log.tmp" "$log"
}

main "$@"
