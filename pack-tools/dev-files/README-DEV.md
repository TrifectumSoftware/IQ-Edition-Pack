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

The launcher starts the instance in offline mode as `Dev` by default
(`DEV_USERNAME` changes the name). Multiplayer/online play can be done by
importing `instance.cfg` + `minecraft/` into your normal PrismLauncher as usual.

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
