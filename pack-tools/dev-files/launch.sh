#!/usr/bin/env bash
# Launch the NTM IQ Edition Pack dev workspace with PrismLauncher.
# Linux launcher for the dev zip; see README-DEV.md.
set -euo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INSTANCE_ID="IQ-Edition-Pack"
PRISM_ROOT="${DEV_PRISM_ROOT:-$BASE/.dev-prism}"
INSTANCE_DIR="$PRISM_ROOT/instances/$INSTANCE_ID"
JAVA_DIR="$BASE/.dev-java"
PLAYER_NAME="${DEV_USERNAME:-Dev}"

log() { printf '[IQ-Dev] %s\n' "$*"; }
die() { printf '[IQ-Dev] ERROR: %s\n' "$*" >&2; exit 1; }

auto_update_pack() {
  if [ "${DEV_AUTO_UPDATE:-1}" = "0" ]; then return 0; fi
  local repo="$BASE/minecraft"
  [ -d "$repo/.git" ] || return 0
  if ! command -v git >/dev/null 2>&1; then
    log "git not found; skipping pack auto-update."
    return 0
  fi
  log "Checking for pack updates from origin/main..."
  if ! GIT_TERMINAL_PROMPT=0 git -c credential.helper= -c "http.https://github.com/.extraheader=" -C "$repo" fetch --quiet origin main 2>/dev/null; then
    log "Auto-update check failed (offline or git auth unavailable); continuing with local pack."
    return 0
  fi
  local old_sha new_sha
  old_sha="$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)"
  new_sha="$(git -C "$repo" rev-parse FETCH_HEAD 2>/dev/null || true)"
  if [ -z "$new_sha" ] || [ "$old_sha" = "$new_sha" ]; then
    log "Pack is up to date ($(git -C "$repo" log -1 --format='%h %s' 2>/dev/null || echo unknown))."
    return 0
  fi
  if git -C "$repo" merge --ff-only --quiet FETCH_HEAD 2>/dev/null; then
    log "Updated pack to $(git -C "$repo" log -1 --format='%h %s')."
  else
    log "Update available ($(git -C "$repo" log -1 --format='%h' "$new_sha" 2>/dev/null || echo "$new_sha")), but local changes conflict; skipping auto-update. Run ./update.sh --force to update and back up your changes."
  fi
}


find_prism() {
  if [ -n "${PRISM_LAUNCHER:-}" ]; then
    if [ -x "$PRISM_LAUNCHER" ]; then printf '%s\n' "$PRISM_LAUNCHER"; return 0; fi
    if command -v "$PRISM_LAUNCHER" >/dev/null 2>&1; then command -v "$PRISM_LAUNCHER"; return 0; fi
  fi
  local name path
  for name in prismlauncher PrismLauncher prismlauncher.AppImage; do
    if command -v "$name" >/dev/null 2>&1; then command -v "$name"; return 0; fi
  done
  for path in \
    "$HOME/.local/bin/prismlauncher" \
    "$HOME/.local/bin/PrismLauncher" \
    "$HOME/Applications/PrismLauncher/prismlauncher" \
    "$HOME/Applications/PrismLauncher/PrismLauncher" \
    "$HOME/Applications/PrismLauncher.AppImage" \
    "/usr/bin/prismlauncher" \
    "/usr/local/bin/prismlauncher" \
    "/opt/PrismLauncher/prismlauncher" \
    "/opt/prismlauncher/prismlauncher"; do
    if [ -x "$path" ]; then printf '%s\n' "$path"; return 0; fi
  done
  if command -v flatpak >/dev/null 2>&1 && flatpak info org.prismlauncher.PrismLauncher >/dev/null 2>&1; then
    printf '%s\n' "flatpak:org.prismlauncher.PrismLauncher"
    return 0
  fi
  return 1
}

java_major() {
  local java_bin="$1" line
  [ -x "$java_bin" ] || return 1
  line="$("$java_bin" -version 2>&1 | head -n 1 || true)"
  if [[ "$line" =~ version\ \"([0-9]+) ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
    return 0
  fi
  return 1
}

find_java25() {
  local candidates=() j
  [ -n "${JAVA25_HOME:-}" ] && candidates+=("$JAVA25_HOME/bin/java")
  [ -n "${JAVA_HOME:-}" ] && candidates+=("$JAVA_HOME/bin/java")
  if command -v java >/dev/null 2>&1; then candidates+=("$(command -v java)"); fi
  for j in "$JAVA_DIR"/*/bin/java; do [ -x "$j" ] && candidates+=("$j"); done
  for j in \
    "$HOME"/.local/share/PrismLauncher/java/*/bin/java \
    "$HOME"/.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher/java/*/bin/java; do
    [ -x "$j" ] && candidates+=("$j")
  done
  for j in "${candidates[@]}"; do
    if [ "$(java_major "$j" 2>/dev/null || true)" = "25" ]; then
      printf '%s\n' "$j"
      return 0
    fi
  done
  return 1
}

download_java25() {
  local arch url tmp extract_root java_bin dest
  case "$(uname -m)" in
    x86_64|amd64) arch="x64" ;;
    aarch64|arm64) arch="aarch64" ;;
    *) die "Unsupported CPU architecture: $(uname -m)" ;;
  esac
  if command -v curl >/dev/null 2>&1; then
    :
  elif ! command -v wget >/dev/null 2>&1; then
    die "Need curl or wget to download Java 25 automatically."
  fi
  url="https://api.adoptium.net/v3/binary/latest/25/ga/linux/${arch}/jre/hotspot/normal/eclipse"
  mkdir -p "$JAVA_DIR"
  tmp="$(mktemp -d "$JAVA_DIR/.download.XXXXXX")"
  log "Java 25 not found; downloading Eclipse Temurin 25 JRE (${arch})..."
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 20 -o "$tmp/jre25.tar.gz" "$url" || { rm -rf "$tmp"; die "Java 25 download failed"; }
  else
    wget -O "$tmp/jre25.tar.gz" "$url" || { rm -rf "$tmp"; die "Java 25 download failed"; }
  fi
  tar -xzf "$tmp/jre25.tar.gz" -C "$tmp" || { rm -rf "$tmp"; die "Could not extract Java 25 archive"; }
  extract_root="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
  [ -n "$extract_root" ] || { rm -rf "$tmp"; die "Java 25 archive was empty"; }
  java_bin="$extract_root/bin/java"
  [ -x "$java_bin" ] || { rm -rf "$tmp"; die "Java 25 archive did not contain bin/java"; }
  dest="$JAVA_DIR/temurin-25"
  rm -rf "$dest"
  mv "$extract_root" "$dest"
  rm -rf "$tmp"
  [ -x "$dest/bin/java" ] || die "Failed to install Java 25 into $dest"
  printf '%s\n' "$dest/bin/java"
}

prism_data_dirs() {
  printf '%s\n' \
    "${XDG_DATA_HOME:-$HOME/.local/share}/PrismLauncher" \
    "$HOME/.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher" \
    "$HOME/Library/Application Support/PrismLauncher"
}

share_prism_cache() {
  local name="$1" base
  if [ -e "$PRISM_ROOT/$name" ] || [ -L "$PRISM_ROOT/$name" ]; then return 0; fi
  while IFS= read -r base; do
    if [ -d "$base/$name" ]; then
      ln -s "$base/$name" "$PRISM_ROOT/$name" 2>/dev/null && return 0 || true
    fi
  done < <(prism_data_dirs)
  mkdir -p "$PRISM_ROOT/$name"
}

write_prism_cfg() {
  cat > "$PRISM_ROOT/prismlauncher.cfg" <<EOF
[General]
ApplicationTheme=system
AutomaticJavaDownload=true
AutomaticJavaSwitch=true
ConfigVersion=1.3
IconTheme=flat_white
IgnoreJavaWizard=true
InstanceDir=instances
JavaDir=java
Language=en_US
LastOfflinePlayerName=$PLAYER_NAME
PastebinURL=
SelectedInstance=$INSTANCE_ID
ShowConsole=false
ShowConsoleOnError=true
SkipModpackUpdatePrompt=true
UseSystemLocale=false
UserAskedAboutAutomaticJavaDownload=true
EOF
}

copy_prism_accounts() {
  if [ -s "$PRISM_ROOT/accounts.json" ]; then return 0; fi
  local base found=""
  while IFS= read -r base; do
    if [ -s "$base/accounts.json" ]; then
      found="$base/accounts.json"
      break
    fi
  done < <(prism_data_dirs)
  if [ -n "$found" ]; then
    cp -f "$found" "$PRISM_ROOT/accounts.json"
    chmod 600 "$PRISM_ROOT/accounts.json" 2>/dev/null || true
    log "Using existing PrismLauncher account list: $found"
    return 0
  fi
  return 1
}

auto_update_pack

PRISM_BIN="$(find_prism)" || die "PrismLauncher not found. Install PrismLauncher, or set PRISM_LAUNCHER to its executable."
JAVA_BIN="$(find_java25 || true)"
if [ -z "$JAVA_BIN" ]; then
  JAVA_BIN="$(download_java25)"
fi
[ -n "$JAVA_BIN" ] || die "Unable to locate or install Java 25."
log "PrismLauncher: $PRISM_BIN"
log "Java 25: $JAVA_BIN"

mkdir -p "$PRISM_ROOT/instances" "$INSTANCE_DIR"
write_prism_cfg
if ! copy_prism_accounts; then
  die "No PrismLauncher Microsoft account found. Open PrismLauncher once, sign in, then run this script again."
fi
for cache in assets libraries meta java icons themes translations catpacks iconthemes; do
  share_prism_cache "$cache"
done

# Refresh the isolated Prism instance metadata from the workspace copy.
cp -f "$BASE/instance.cfg" "$INSTANCE_DIR/instance.cfg"
cp -f "$BASE/mmc-pack.json" "$INSTANCE_DIR/mmc-pack.json"
[ -f "$BASE/.packignore" ] && cp -f "$BASE/.packignore" "$INSTANCE_DIR/.packignore"
rm -rf "$INSTANCE_DIR/patches" "$INSTANCE_DIR/libraries"
cp -a "$BASE/patches" "$INSTANCE_DIR/patches"
cp -a "$BASE/libraries" "$INSTANCE_DIR/libraries"

if [ -L "$INSTANCE_DIR/minecraft" ]; then
  rm -f "$INSTANCE_DIR/minecraft"
elif [ -e "$INSTANCE_DIR/minecraft" ]; then
  rm -rf "$INSTANCE_DIR/minecraft"
fi
ln -s "$BASE/minecraft" "$INSTANCE_DIR/minecraft"

# Configure Java 25 in the generated instance.cfg (do not modify tracked files).
tmp_cfg="$(mktemp)"
awk -v jp="$JAVA_BIN" '
  BEGIN { in_general = 0; wrote_java = 0 }
  /^\[General\]$/ {
    in_general = 1
    print
    print "JavaPath=" jp
    print "JoinServerOnLaunch=false"
    print "JoinServerOnLaunchAddress="
    print "JoinWorldOnLaunch="
    wrote_java = 1
    next
  }
  /^\[/ { in_general = 0 }
  in_general && /^JavaPath=/ { next }
  in_general && /^JoinServerOnLaunch=/ { next }
  in_general && /^JoinServerOnLaunchAddress=/ { next }
  in_general && /^JoinWorldOnLaunch=/ { next }
  { print }
  END { if (!wrote_java) exit 3 }
' "$INSTANCE_DIR/instance.cfg" > "$tmp_cfg" || { rm -f "$tmp_cfg"; die "Could not update generated instance.cfg"; }
mv "$tmp_cfg" "$INSTANCE_DIR/instance.cfg"

# Keep AutomaticJava=false if present in the base instance.cfg.
if grep -q '^AutomaticJava=' "$INSTANCE_DIR/instance.cfg"; then
  sed -i 's/^AutomaticJava=.*/AutomaticJava=false/' "$INSTANCE_DIR/instance.cfg"
fi

log "Workspace / git repo: $BASE/minecraft"
log "Prism root: $PRISM_ROOT"
log "Launching as offline player '$PLAYER_NAME'..."

if [[ "$PRISM_BIN" == flatpak:* ]]; then
  exec flatpak run org.prismlauncher.PrismLauncher --dir "$PRISM_ROOT" --launch "$INSTANCE_ID" --offline "$PLAYER_NAME"
else
  exec "$PRISM_BIN" --dir "$PRISM_ROOT" --launch "$INSTANCE_ID" --offline "$PLAYER_NAME"
fi
