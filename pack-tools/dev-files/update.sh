#!/usr/bin/env bash
# Pull the latest NTM IQ Edition Pack into this dev workspace.
# Player-specific options/configs are preserved.
set -euo pipefail
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$BASE/minecraft"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1
[ -d "$REPO/.git" ] || { echo "missing git repo: $REPO" >&2; exit 1; }
command -v git >/dev/null || { echo "git not found" >&2; exit 1; }

PLAYER_PATHS=(
  "options.txt" "optionsshaders.txt" "optionsof.txt" "optionsnf.txt"
  "options_shaders.cfg" "options_skinport.txt"
  "localconfig.cfg" "usernamecache.json" "knownkeys.txt" "settings.rtg" "servers.dat"
  "config/rightproperguiscale.cfg"
  "config/angelica-options.json" "config/angelica.cfg"
  "config/angelica-compat.cfg" "config/angelica-modules.cfg"
  "config/InGameInfoXML.cfg" "config/InGameInfoXML"
  "config/NEI/client.cfg" "config/NEI/guidfilters.cfg" "config/NEI/guicraftablesblacklist.cfg"
  "config/Schematica.cfg" "config/betterquesting/questbook.cfg"
  "journeymap/config"
)
BACKUP="$(mktemp -d "${TMPDIR:-/tmp}/iq-player.XXXXXX")"
trap 'rm -rf "$BACKUP"' EXIT
snapshot_player() {
  local rel
  for rel in "${PLAYER_PATHS[@]}"; do
    [ -e "$REPO/$rel" ] || continue
    mkdir -p "$BACKUP/$(dirname "$rel")"
    cp -a "$REPO/$rel" "$BACKUP/$rel"
  done
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    case "$rel" in config/betterquesting/*|config/hbmConfig/*|config/hbmRecipes/*|config/mod-director/*|config/txloader/*) continue ;; esac
    [ -e "$REPO/$rel" ] || continue
    mkdir -p "$BACKUP/$(dirname "$rel")"
    cp -a "$REPO/$rel" "$BACKUP/$rel"
  done < <(git -C "$REPO" diff -z --name-only HEAD -- config journeymap serverutilities 2>/dev/null || true)
}
restore_player() {
  local rel
  [ -d "$BACKUP" ] || return 0
  for rel in "${PLAYER_PATHS[@]}"; do
    [ -e "$BACKUP/$rel" ] || continue
    if [ -d "$BACKUP/$rel" ] && [ ! -L "$BACKUP/$rel" ]; then rm -rf "$REPO/$rel"; else rm -f "$REPO/$rel"; fi
    mkdir -p "$REPO/$(dirname "$rel")"
    cp -a "$BACKUP/$rel" "$REPO/$rel"
  done
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    if [ -d "$BACKUP/$rel" ] && [ ! -L "$BACKUP/$rel" ]; then rm -rf "$REPO/$rel"; else rm -f "$REPO/$rel"; fi
    mkdir -p "$REPO/$(dirname "$rel")"
    cp -a "$BACKUP/$rel" "$REPO/$rel"
  done < <(cd "$BACKUP" && find . -type f -print0 2>/dev/null | sed -z 's#^\./##')
}

echo "Fetching origin/main..."
git -C "$REPO" fetch origin main
NEW="$(git -C "$REPO" rev-parse FETCH_HEAD)"
OLD="$(git -C "$REPO" rev-parse HEAD)"
if [ "$OLD" = "$NEW" ]; then
  echo "Already up to date: $(git -C "$REPO" log -1 --format='%h %s')"
  exit 0
fi
snapshot_player
if [ "$FORCE" = "1" ]; then
  if [ -n "$(git -C "$REPO" status --porcelain)" ]; then
    git -C "$REPO" diff > "$BASE/.dev-update-local.patch"
    echo "Backed up local tracked changes to $BASE/.dev-update-local.patch"
  fi
  git -C "$REPO" reset --hard "$NEW"
  restore_player
  echo "Reset workspace to latest: $(git -C "$REPO" log -1 --format='%h %s') (player options/configs preserved)"
else
  if ! git -C "$REPO" merge --ff-only "$NEW"; then
    echo "Local changes conflict with the update. Re-run with --force (preserves player options/configs and saves a patch backup) or commit/stash your changes." >&2
    exit 1
  fi
  restore_player
  echo "Updated workspace to: $(git -C "$REPO" log -1 --format='%h %s') (player options/configs preserved)"
fi
