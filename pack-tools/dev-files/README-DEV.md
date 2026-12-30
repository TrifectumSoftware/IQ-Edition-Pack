# NTM IQ Edition Pack — Dev Workspace Zip

This zip is a self-contained **developer workspace**: it is a PrismLauncher
instance plus a bundled git repository and cross-platform launch scripts. You
do not need to import anything by hand.

## Requirements

- **PrismLauncher** installed (Linux/Windows), signed in at least once with a
  Microsoft account that owns Minecraft (PrismLauncher requires this even for
  offline CLI launches; the script copies your existing `accounts.json` into the
  workspace-local `.dev-prism/` root). The launcher script auto-detects
  PrismLauncher; if it is somewhere unusual, set `PRISM_LAUNCHER` to its
  executable path.
- Internet access on the first launch (PrismLauncher downloads Minecraft/Forge
  libraries/assets/metadata into `.dev-prism/`, and FalsePatternLib fetches its
  dependency jars into `minecraft/falsepattern/` on first run unless cached).
- **Java 25** is found automatically (Prism runtime, `JAVA25_HOME`/`JAVA_HOME`,
  or `java` on PATH). If none is installed, the launcher script downloads
  Eclipse Temurin 25 JRE into `.dev-java/` (no system changes).

## Launch

### Linux

```bash
chmod +x launch.sh   # if your unzip lost the executable bit
./launch.sh
```

### Windows

Double-click `launch.bat`, or from PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\launch.ps1
```

The launcher finds PrismLauncher via `PRISM_LAUNCHER`, PATH, the registry,
standard install folders, and common folders on every drive (for example
`F:\apps\PrismLauncher`). If it still cannot find it, a file picker / prompt
asks for `prismlauncher.exe` once and saves the path to `.prism-path.txt`.

The launcher starts the normal Minecraft title screen in offline mode as
`Dev` by default (`DEV_USERNAME` changes the name). Multiplayer/online play can
be done by importing `instance.cfg` + `minecraft/` into your normal
PrismLauncher as usual. Auto-join is explicitly disabled (`JoinWorldOnLaunch=`
is empty); the client never loads straight into a world.

## Auto-update (remote)

Each launch checks `origin/main` (the GitHub repo) and fast-forwards the
`minecraft/` git repo when possible. If local edits or commits conflict with an
update, the launcher automatically backs them up to `.dev-update-backups/`
(including a patch, any untracked files, a backup branch for local commits, and
`options.txt`), keeps worlds/screenshots untouched, and resets pack files to the
latest commit. Local quest edits under `config/betterquesting/DefaultQuests`,
`resources`, and `DefaultQuests*.json*` are reapplied with a 3-way merge; on a
same-file conflict the local version wins and the backup copy stays in
`.dev-update-backups/<timestamp>/`. If `git-lfs` is missing (or files come
back as LFS pointers), the launcher downloads the changed pack files directly
from GitHub, including the real jars, without requiring `git-lfs`; local quest
edits and `options.txt` are kept. The launcher scripts also refresh themselves
from `minecraft/pack-tools/dev-files` after updates.

Manual update scripts in the workspace root:

```bash
./update.sh             # Linux: fast-forward to latest origin/main
./update.sh --force     # backup local tracked diff, reset to latest
powershell -ExecutionPolicy Bypass -File .\update.ps1          # Windows
powershell -ExecutionPolicy Bypass -File .\update.ps1 -Force   # reset to latest
```

Set `DEV_AUTO_UPDATE=0` to disable the launch-time update check. Updated files
include mods, configs, quests, and the latest NTM: IQ Edition jar. Root launcher
scripts refresh themselves from `minecraft/pack-tools/dev-files` after a
successful update, so a one-time script replacement is enough.

## Editing and committing

The Minecraft game directory is a full git repository with LFS objects bundled:

```bash
cd minecraft
git status
git log -1
git remote -v
# edit configs/mods/quests here, then:
git add -A
git commit -m "my change"
git push
```

PrismLauncher runs against this live `minecraft/` directory (via a generated
symlink/junction), so edits and commits are immediately seen by the game on the
next launch. Machine-local runtime state stays outside the git repo:

- `.dev-prism/` — generated isolated PrismLauncher root (delete to reset)
- `.dev-java/` — auto-downloaded Temurin 25 JRE, if used (delete to re-detect)

## Notes

- On Linux, `launch.sh` reuses existing `assets/`, `libraries/` and `meta/` from
  your local PrismLauncher cache when present; on Windows it junctions the
  `%APPDATA%\PrismLauncher` caches. Otherwise PrismLauncher downloads what it
  needs on first run.
- The instance metadata (`instance.cfg`, `mmc-pack.json`, `patches/`,
  `libraries/`) comes from the pack's `pack-tools/instance-files/`, including
  LWJGL3ify 3.1.3 / LWJGL 3.4.3 and Java 25 settings.
- The repo inside `minecraft/` is the same commit as the release build, so you
  can branch, edit and push directly from the extracted zip.
