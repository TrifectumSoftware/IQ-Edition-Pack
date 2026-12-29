#!/usr/bin/env bash
# Pull the latest NTM IQ Edition Pack into this dev workspace.
set -euo pipefail
BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$BASE/minecraft"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1
[ -d "$REPO/.git" ] || { echo "missing git repo: $REPO" >&2; exit 1; }
command -v git >/dev/null || { echo "git not found" >&2; exit 1; }
echo "Fetching origin/main..."
git -C "$REPO" fetch origin main
NEW="$(git -C "$REPO" rev-parse FETCH_HEAD)"
OLD="$(git -C "$REPO" rev-parse HEAD)"
if [ "$OLD" = "$NEW" ]; then
  echo "Already up to date: $(git -C "$REPO" log -1 --format='%h %s')"
  exit 0
fi
if [ "$FORCE" = "1" ]; then
  if [ -n "$(git -C "$REPO" status --porcelain)" ]; then
    git -C "$REPO" diff > "$BASE/.dev-update-local.patch"
    echo "Backed up local tracked changes to $BASE/.dev-update-local.patch"
  fi
  git -C "$REPO" reset --hard "$NEW"
  echo "Reset workspace to latest: $(git -C "$REPO" log -1 --format='%h %s')"
else
  if ! git -C "$REPO" merge --ff-only "$NEW"; then
    echo "Local changes conflict with the update. Re-run with --force (saves a patch backup) or commit/stash your changes." >&2
    exit 1
  fi
  echo "Updated workspace to: $(git -C "$REPO" log -1 --format='%h %s')"
fi
