#!/usr/bin/env bash
set -euo pipefail

staging=${1:?usage: dots-restic-snapshot STAGING_DIR}
staging="${staging%/}"
if [ -z "$staging" ] || [ "$staging" = "/" ]; then
  echo "dots-restic-snapshot: refusing unsafe staging dir" >&2
  exit 2
fi
work="${staging}.new"
old="${staging}.old"
units=(
  sonarr.service
  radarr.service
  prowlarr.service
  qbittorrent.service
  jellyfin.service
  audiobookshelf.service
  calibre-web.service
)
sources=(
  sonarr
  radarr
  private/prowlarr
  qBittorrent
  jellyfin
  audiobookshelf
  calibre-web
)
active=()

restart_services() {
  if ((${#active[@]})); then
    systemctl start "${active[@]}"
  fi
}

cleanup() {
  rm -rf -- "$work"
  # Restore the previous staging tree if the swap failed mid-way.
  if [ ! -e "$staging" ] && [ -e "$old" ]; then
    mv -- "$old" "$staging" || true
  fi
  restart_services
}

for unit in "${units[@]}"; do
  if systemctl is-active --quiet "$unit"; then
    active+=("$unit")
  fi
done

# Restic must never read a partial copy. Any stop/copy failure reaches this
# trap, which restores only the services that were active before preparation.
trap cleanup EXIT
if ((${#active[@]})); then
  systemctl stop "${active[@]}"
fi

rm -rf -- "$work"
install -d -m 0700 "$work"
for source in "${sources[@]}"; do
  if [ ! -d "/var/lib/$source" ]; then
    echo "dots-restic-snapshot: skipping missing /var/lib/$source" >&2
    continue
  fi
  destination="$work/${source##*/}"
  excludes=(
    --exclude='MediaCover/'
    --exclude='logs/'
    --exclude='Cache/'
    --exclude='CachedData/'
    --exclude='Code Cache/'
    --exclude='GPUCache/'
    --exclude='ShaderCache/'
    --exclude='node_modules/'
    --exclude='.direnv/'
    --exclude='target/'
    --exclude='zig-cache/'
    --exclude='zig-out/'
    --exclude='.venv/'
    --exclude='__pycache__/'
  )
  if [ "$source" = jellyfin ]; then
    excludes+=(
      --exclude='/metadata/'
      --exclude='/log/'
    )
  fi
  install -d -m 0700 "$destination"
  rsync -aHAX --numeric-ids "${excludes[@]}" \
    "/var/lib/$source/" "$destination/"
done

# Replace the previous staging tree only after every source copied cleanly.
rm -rf -- "$old"
if [ -e "$staging" ]; then
  mv -- "$staging" "$old"
fi
mv -- "$work" "$staging"
rm -rf -- "$old"

# Clear the trap before restarting so restart_services never runs twice.
trap - EXIT
# The upload, prune, and integrity check run after services are back online.
restart_services
