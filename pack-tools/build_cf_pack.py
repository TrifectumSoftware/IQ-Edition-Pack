#!/usr/bin/env python3
"""Build a CurseForge-importable modpack zip from the tracked game files.

The CurseForge launcher expects a manifest.json at the zip root plus an
``overrides/`` folder containing the files copied into the new instance's game
directory.  All tracked pack files (mods, configs, quests, resource packs, ...)
are shipped in overrides; repository/CI metadata (``.github`` and ``pack-tools``)
is excluded.
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import subprocess
import zipfile
from pathlib import Path

REPO_METADATA_FILES = {
    ".gitattributes",
    ".gitignore",
    "CODEOWNERS",
    "README.md",
}
REPO_METADATA_DIRS = {".github", "pack-tools"}
SKIP_FILE_PATTERNS = ("*.lock", "*.tmp", "hs_err_pid*.log")


def tracked_files(repo: Path) -> list[str]:
    raw = subprocess.check_output(
        ["git", "-C", str(repo), "ls-files", "-z"]
    )
    paths = []
    for item in raw.decode("utf-8").split("\0"):
        if not item:
            continue
        path = Path(item)
        if path.parts[0] in REPO_METADATA_DIRS:
            continue
        if len(path.parts) == 1 and path.name in REPO_METADATA_FILES:
            continue
        if any(fnmatch.fnmatch(path.name, pat) for pat in SKIP_FILE_PATTERNS):
            continue
        paths.append(item)
    return sorted(paths)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo-root", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()

    repo = Path(args.repo_root).resolve()
    output = Path(args.output).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)

    manifest = {
        "manifestType": "minecraftModpack",
        "manifestVersion": 1,
        "name": "NTM IQ Edition Pack",
        "version": args.version,
        "author": "TrifectumSoftware",
        "files": [],
        "overrides": "overrides",
        "minecraft": {
            "version": "1.7.10",
            "modLoaders": [
                {"id": "forge-10.13.4.1614", "primary": True}
            ],
        },
    }

    files = tracked_files(repo)
    with zipfile.ZipFile(
        output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6
    ) as zf:
        zf.writestr(
            "manifest.json",
            json.dumps(manifest, indent=2, ensure_ascii=False) + "\n",
        )
        for rel in files:
            src = repo / rel
            if not src.is_file():
                continue
            zf.write(src, f"overrides/{rel}")

    print(f"Built CurseForge pack: {output} ({output.stat().st_size} bytes, {len(files)} files)")


if __name__ == "__main__":
    main()
