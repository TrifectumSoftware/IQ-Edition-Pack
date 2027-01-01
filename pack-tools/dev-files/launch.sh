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

is_pack_content_path() {
  case "$1" in
    config/betterquesting/*|config/hbmConfig/*|config/hbmRecipes/*|config/mod-director/*|config/txloader/*) return 0 ;;
    *) return 1 ;;
  esac
}

is_player_path() {
  case "$1" in
    options.txt|optionsshaders.txt|optionsof.txt|optionsnf.txt|options_shaders.cfg|options_skinport.txt|localconfig.cfg|usernamecache.json|knownkeys.txt|settings.rtg|servers.dat) return 0 ;;
    config/rightproperguiscale.cfg|config/angelica-options.json|config/angelica.cfg|config/angelica-compat.cfg|config/angelica-modules.cfg|config/InGameInfoXML.cfg|config/InGameInfoXML/*|config/NEI/client.cfg|config/NEI/guidfilters.cfg|config/NEI/guicraftablesblacklist.cfg|config/Schematica.cfg|config/betterquesting/questbook.cfg|journeymap/config/*) return 0 ;;
  esac
  return 1
}

snapshot_player_files() {
  local repo="$1" dest="$2" rel
  mkdir -p "$dest"
  for rel in "${PLAYER_PATHS[@]}"; do
    [ -e "$repo/$rel" ] || continue
    mkdir -p "$dest/$(dirname "$rel")"
    cp -a "$repo/$rel" "$dest/$rel" 2>/dev/null || true
  done
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    if is_pack_content_path "$rel"; then continue; fi
    [ -e "$repo/$rel" ] || continue
    mkdir -p "$dest/$(dirname "$rel")"
    cp -a "$repo/$rel" "$dest/$rel" 2>/dev/null || true
  done < <(git -C "$repo" diff -z --name-only HEAD -- config journeymap serverutilities 2>/dev/null || true)
}

restore_player_files() {
  local repo="$1" backup="$2" rel
  [ -d "$backup" ] || return 0
  for rel in "${PLAYER_PATHS[@]}"; do
    [ -e "$backup/$rel" ] || continue
    if [ -d "$backup/$rel" ] && [ ! -L "$backup/$rel" ]; then rm -rf "$repo/$rel"; else rm -f "$repo/$rel"; fi
    mkdir -p "$repo/$(dirname "$rel")"
    cp -a "$backup/$rel" "$repo/$rel" 2>/dev/null || true
  done
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    if is_pack_content_path "$rel"; then continue; fi
    [ -e "$backup/$rel" ] || continue
    if [ -d "$backup/$rel" ] && [ ! -L "$backup/$rel" ]; then rm -rf "$repo/$rel"; else rm -f "$repo/$rel"; fi
    mkdir -p "$repo/$(dirname "$rel")"
    cp -a "$backup/$rel" "$repo/$rel" 2>/dev/null || true
  done < <(cd "$backup" && find . -type f -print0 2>/dev/null | sed -z 's#^\./##')
}

sync_launcher_files() {
  local dev="$BASE/minecraft/pack-tools/dev-files"
  [ -d "$dev" ] || return 0
  local name
  for name in launch.sh launch.ps1 launch.bat update.sh update.ps1 update.bat README-DEV.md; do
    [ -f "$dev/$name" ] || continue
    if ! cmp -s "$dev/$name" "$BASE/$name"; then
      cp "$dev/$name" "$BASE/$name" 2>/dev/null || true
      case "$name" in *.sh) chmod +x "$BASE/$name" 2>/dev/null || true ;; esac
    fi
  done
}

repair_pack_update() {
  local repo="$1"
  local stamp backup old_head rel
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="$BASE/.dev-update-backups/$stamp"
  mkdir -p "$backup/untracked"
  git -C "$repo" diff HEAD --binary > "$backup/local.patch" 2>/dev/null || true
  git -C "$repo" status --porcelain > "$backup/status.txt" 2>/dev/null || true
  old_head="$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)"
  [ -n "$old_head" ] && git -C "$repo" branch -f "update-backup-$stamp" "$old_head" 2>/dev/null || true
  [ -f "$repo/options.txt" ] && cp "$repo/options.txt" "$backup/options.txt" 2>/dev/null || true
  snapshot_player_files "$repo" "$backup/player"
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    local src="$repo/$rel" dst="$backup/untracked/$rel"
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst" 2>/dev/null || true
  done < <(git -C "$repo" ls-files -z --others --exclude-standard 2>/dev/null)
  local local_quest="$backup/local-quest"
  mkdir -p "$local_quest"
  for qname in DefaultQuests resources DefaultQuests.json.gz DefaultQuests.json; do
    if [ -e "$repo/config/betterquesting/$qname" ]; then
      cp -a "$repo/config/betterquesting/$qname" "$local_quest/" 2>/dev/null || true
    fi
  done
  local quest_paths=(
    "config/betterquesting/DefaultQuests"
    "config/betterquesting/resources"
    "config/betterquesting/DefaultQuests.json.gz"
    "config/betterquesting/DefaultQuests.json"
  )
  local mb
  mb="$(git -C "$repo" merge-base HEAD FETCH_HEAD 2>/dev/null || true)"
  if [ -n "$mb" ] && [ "$mb" != "$old_head" ]; then
    git -C "$repo" diff --binary "$mb..HEAD" -- "${quest_paths[@]}" > "$backup/quest-committed.patch" 2>/dev/null || true
  fi
  git -C "$repo" diff --binary HEAD -- "${quest_paths[@]}" > "$backup/quest-working.patch" 2>/dev/null || true
  if ! git -C "$repo" reset --hard --quiet FETCH_HEAD 2>/dev/null; then
    git -C "$repo" clean -fd --quiet 2>/dev/null || true
    git -C "$repo" reset --hard --quiet FETCH_HEAD 2>/dev/null || return 1
  fi
  git -C "$repo" clean -fd --quiet 2>/dev/null || true
  for patch_name in quest-committed.patch quest-working.patch; do
    if [ -s "$backup/$patch_name" ]; then
      git -C "$repo" apply --3way --whitespace=nowarn "$backup/$patch_name" 2>/dev/null || true
    fi
  done
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    case "$rel" in
      config/betterquesting/DefaultQuests*|config/betterquesting/resources*)
        sub="${rel#config/betterquesting/}"
        if [ -f "$local_quest/$sub" ]; then
          mkdir -p "$(dirname "$repo/$rel")"
          cp "$local_quest/$sub" "$repo/$rel" 2>/dev/null || true
          git -C "$repo" add -- "$rel" 2>/dev/null || true
          git -C "$repo" reset -q HEAD -- "$rel" 2>/dev/null || true
        fi
        ;;
    esac
  done < <(git -C "$repo" diff --name-only --diff-filter=U 2>/dev/null)
  git -C "$repo" reset -q 2>/dev/null || true
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    local src="$backup/untracked/$rel" dst="$repo/$rel"
    [ -f "$src" ] || continue
    if ! git -C "$repo" ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then
      mkdir -p "$(dirname "$dst")"
      cp "$src" "$dst" 2>/dev/null || true
    fi
  done < <(cd "$backup/untracked" && find . -type f -print0 2>/dev/null | sed -z 's#^\./##')
  restore_player_files "$repo" "$backup/player"
  [ -f "$backup/options.txt" ] && cp "$backup/options.txt" "$repo/options.txt" 2>/dev/null || true
  return 0
}

urlencode_seg() {
  local s="$1" out="" c i hex
  local LC_ALL=C
  for ((i=0; i<${#s}; i++)); do
    c="${s:i:1}"
    case "$c" in
      [a-zA-Z0-9._~-]) out+="$c" ;;
      *) printf -v hex '%%%02X' "'$c"; out+="$hex" ;;
    esac
  done
  printf '%s' "$out"
}

urlencode_path() {
  local rest="$1" out="" seg
  while [[ "$rest" == */* ]]; do
    seg="${rest%%/*}"
    rest="${rest#*/}"
    out+="$(urlencode_seg "$seg")/"
  done
  out+="$(urlencode_seg "$rest")"
  printf '%s' "$out"
}

manual_pack_update() {
  local repo="$1" old="$2" new="$3"
  local stamp backup untracked local_quest old_head mb line st rel is_quest dest enc raw media url blob_size tmp
  local -A local_modified=()
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup="$BASE/.dev-update-backups/$stamp"
  untracked="$backup/untracked"
  local_quest="$backup/local-quest"
  mkdir -p "$untracked" "$local_quest"
  git -C "$repo" diff HEAD --binary > "$backup/local.patch" 2>/dev/null || true
  git -C "$repo" status --porcelain > "$backup/status.txt" 2>/dev/null || true
  old_head="$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)"
  [ -n "$old_head" ] && git -C "$repo" branch -f "update-backup-$stamp" "$old_head" 2>/dev/null || true
  [ -f "$repo/options.txt" ] && cp "$repo/options.txt" "$backup/options.txt" 2>/dev/null || true
  snapshot_player_files "$repo" "$backup/player"
  while IFS= read -r -d '' rel; do
    [ -n "$rel" ] || continue
    mkdir -p "$(dirname "$untracked/$rel")"
    cp "$repo/$rel" "$untracked/$rel" 2>/dev/null || true
  done < <(git -C "$repo" ls-files -z --others --exclude-standard 2>/dev/null)
  for qname in DefaultQuests resources DefaultQuests.json.gz DefaultQuests.json; do
    if [ -e "$repo/config/betterquesting/$qname" ]; then
      cp -a "$repo/config/betterquesting/$qname" "$local_quest/" 2>/dev/null || true
    fi
  done
  local quest_paths=(
    "config/betterquesting/DefaultQuests"
    "config/betterquesting/resources"
    "config/betterquesting/DefaultQuests.json.gz"
    "config/betterquesting/DefaultQuests.json"
  )
  mb="$(git -C "$repo" merge-base HEAD "$new" 2>/dev/null || true)"
  if [ -n "$mb" ]; then
    while IFS= read -r rel; do
      [ -n "$rel" ] && local_modified["$rel"]=1
    done < <(git -C "$repo" diff --name-only "$mb" HEAD -- "${quest_paths[@]}" 2>/dev/null)
  fi
  while IFS= read -r rel; do
    [ -n "$rel" ] && local_modified["$rel"]=1
  done < <(git -C "$repo" diff --name-only HEAD -- "${quest_paths[@]}" 2>/dev/null)
  while IFS= read -r rel; do
    [ -n "$rel" ] && local_modified["$rel"]=1
  done < <(git -C "$repo" diff --name-only HEAD -- config journeymap serverutilities options.txt 2>/dev/null)
  while IFS=$'\t' read -r st rel; do
    [ -n "$rel" ] || continue
    st="${st:0:1}"
    is_quest=0
    case "$rel" in
      config/betterquesting/DefaultQuests*|config/betterquesting/resources*|config/betterquesting/DefaultQuests.json.gz|config/betterquesting/DefaultQuests.json) is_quest=1 ;;
    esac
    if [ "$is_quest" = "1" ] && [ -n "${local_modified[$rel]:-}" ]; then continue; fi
    if is_player_path "$rel"; then continue; fi
    if [ -n "${local_modified[$rel]:-}" ]; then continue; fi
    dest="$repo/$rel"
    if [ "$st" = "D" ]; then
      rm -f "$dest" 2>/dev/null || true
      continue
    fi
    enc="$(urlencode_path "$rel")"
    raw="https://raw.githubusercontent.com/TrifectumSoftware/IQ-Edition-Pack/$new/$enc"
    media="https://media.githubusercontent.com/media/TrifectumSoftware/IQ-Edition-Pack/$new/$enc"
    url="$raw"
    blob_size="$(git -C "$repo" cat-file -s "$new:$rel" 2>/dev/null || echo 0)"
    if [ "$blob_size" -lt 300 ] 2>/dev/null && git -C "$repo" cat-file blob "$new:$rel" 2>/dev/null | head -c 60 | grep -q '^version https://git-lfs.github.com/spec/v1'; then
      url="$media"
    fi
    mkdir -p "$(dirname "$dest")"
    tmp="$dest.iqupdate"
    if ! curl -fsSL --retry 3 --connect-timeout 20 -o "$tmp" "$url"; then
      rm -f "$tmp"
      return 1
    fi
    if [ "$(wc -c < "$tmp")" -lt 300 ] && grep -q '^version https://git-lfs.github.com/spec/v1' "$tmp" 2>/dev/null; then
      if ! curl -fsSL --retry 3 --connect-timeout 20 -o "$tmp" "$media"; then
        rm -f "$tmp"
        return 1
      fi
    fi
    mv -f "$tmp" "$dest"
  done < <(git -C "$repo" diff --name-status --no-renames "$old" "$new" 2>/dev/null)
  restore_player_files "$repo" "$backup/player"
  git -C "$repo" reset --mixed --quiet "$new" 2>/dev/null
}

has_lfs_pointers() {
  local repo="$1" old="$2" new="$3" rel f size
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    f="$repo/$rel"
    [ -f "$f" ] || continue
    size="$(wc -c < "$f" 2>/dev/null || echo 0)"
    if [ "$size" -lt 300 ] && grep -q '^version https://git-lfs.github.com/spec/v1' "$f" 2>/dev/null; then
      return 0
    fi
  done < <(git -C "$repo" diff --name-only "$old" "$new" 2>/dev/null)
  return 1
}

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
    sync_launcher_files
    return 0
  fi
  if ! git lfs version >/dev/null 2>&1; then
    log "git-lfs not detected; downloading updated pack files directly..."
    if manual_pack_update "$repo" "$old_sha" "$new_sha"; then
      log "Updated pack to $(git -C "$repo" log -1 --format='%h %s' 2>/dev/null || echo unknown) (local quest changes preserved)."
    else
      log "Direct pack update failed; check your network connection and try again."
    fi
    sync_launcher_files
    return 0
  fi
  local pbackup
  pbackup="$(mktemp -d "${TMPDIR:-/tmp}/iq-player.XXXXXX" 2>/dev/null || echo "$BASE/.dev-update-player-tmp")"
  rm -rf "$pbackup"; mkdir -p "$pbackup"
  snapshot_player_files "$repo" "$pbackup"
  if git -C "$repo" merge --ff-only --quiet FETCH_HEAD 2>/dev/null; then
    restore_player_files "$repo" "$pbackup"
    rm -rf "$pbackup"
    if has_lfs_pointers "$repo" "$old_sha" "$new_sha"; then
      log "Pack files were checked out as git-lfs pointers; downloading real files directly..."
      if manual_pack_update "$repo" "$old_sha" "$new_sha"; then
        log "Updated pack to $(git -C "$repo" log -1 --format='%h %s' 2>/dev/null || echo unknown) (local quest changes preserved)."
      else
        log "Direct pack update failed; check your network connection and try again."
      fi
    else
      log "Updated pack to $(git -C "$repo" log -1 --format='%h %s')."
    fi
  else
    rm -rf "$pbackup"
    log "Local changes or commits conflict with the update; backing them up and resetting pack files to latest..."
    if repair_pack_update "$repo"; then
      if has_lfs_pointers "$repo" "$old_sha" "$new_sha"; then
        log "Pack files were checked out as git-lfs pointers; downloading real files directly..."
        if manual_pack_update "$repo" "$old_sha" "$new_sha"; then
          log "Updated pack to $(git -C "$repo" log -1 --format='%h %s' 2>/dev/null || echo unknown) (local quest changes preserved)."
        else
          log "Direct pack update failed; check your network connection and try again."
        fi
      else
        log "Recovered pack to $(git -C "$repo" log -1 --format='%h %s' 2>/dev/null || echo unknown) (worlds and screenshots untouched; backup in .dev-update-backups)."
      fi
    else
      log "Automatic update recovery failed; see .dev-update-backups for your local changes."
    fi
  fi
  sync_launcher_files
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
