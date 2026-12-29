#!/usr/bin/env python3
"""Create the developer workspace zip from the Prism instance zip.

The dev zip has the same instance/git layout as the Prism release zip plus
launch.sh, launch.ps1, launch.bat and README-DEV.md at the archive root.
Appending to a copy of the Prism zip preserves all existing entries and
permissions without recompressing the large mod/LFS payload.
"""
from __future__ import annotations

import argparse
import shutil
import time
import zipfile
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--prism-zip", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument(
        "--dev-files",
        default=str(Path(__file__).resolve().parent / "dev-files"),
    )
    args = parser.parse_args()

    prism_zip = Path(args.prism_zip).resolve()
    output = Path(args.output).resolve()
    dev_files = Path(args.dev_files).resolve()
    output.parent.mkdir(parents=True, exist_ok=True)

    # Guard: the bundled git repo must not carry CI credentials (actions/checkout
    # stores an ephemeral GITHUB_TOKEN in .git/config extraheader). An expired
    # token makes every auto-update fetch fail with an auth error.
    with zipfile.ZipFile(prism_zip) as zf:
        for name in ("minecraft/.git/config", ".git/config"):
            if name in zf.namelist():
                cfg = zf.read(name).decode("utf-8", "replace")
                if "extraheader" in cfg.lower() or "authorization:" in cfg.lower():
                    raise SystemExit(f"refusing to ship credentials in {name}")

    shutil.copyfile(prism_zip, output)

    added = 0
    with zipfile.ZipFile(output, "a", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        existing = set(zf.namelist())
        for src in sorted(dev_files.iterdir()):
            if not src.is_file():
                continue
            arcname = src.name
            if arcname in existing:
                raise SystemExit(f"entry already exists in prism zip: {arcname}")
            date_time = time.localtime(src.stat().st_mtime)[:6]
            info = zipfile.ZipInfo(arcname, date_time)
            mode = 0o755 if src.suffix == ".sh" else 0o644
            info.external_attr = (mode & 0xFFFF) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            zf.writestr(info, src.read_bytes())
            added += 1

    print(f"Built dev pack: {output} ({output.stat().st_size} bytes, +{added} dev files)")


if __name__ == "__main__":
    main()
