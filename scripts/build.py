#!/usr/bin/env python3
"""Package the mod into dist/<id>-<version>.zip.

That zip is what the game accepts: drag it onto the game window, or use
Mods -> Import mod -> "Choose a .zip or .lua file...".

Requires Python 3.8+, no third-party packages.
"""

import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"

ID_RE = re.compile(r"^[a-z0-9](?:[a-z0-9_-]{0,62}[a-z0-9])?$")
MAX_FILES = 4096
MAX_BYTES = 64 * 1024 * 1024

# What belongs inside the package. Everything else (scripts, README, build
# output) stays out of the zip.
ROOT_FILES = ("metadata.json", "main.lua", "icon.png", "LICENSE")
PACKAGE_DIRS = ("lib", "assets")
HEADER_KEYS = ("name", "id", "version")


def fail(message):
    print("error: " + message, file=sys.stderr)
    raise SystemExit(1)


def load_metadata():
    path = ROOT / "metadata.json"
    if not path.is_file():
        fail("metadata.json is missing")
    try:
        meta = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        fail("metadata.json is not valid JSON: " + str(error))

    for field in ("id", "name", "version"):
        if not meta.get(field):
            fail("metadata.json needs a " + field)

    if not ID_RE.match(meta["id"]):
        fail("id must be 1-64 characters of a-z, 0-9, - and _, starting and "
             "ending with a letter or number: " + meta["id"])

    meta.setdefault("main", "main.lua")
    return meta


def read_header(path):
    """Read the -- key: value comment lines at the top of a .lua file."""
    header = {}
    for line in path.read_text(encoding="utf-8").splitlines()[:10]:
        if not line.startswith("--") or ":" not in line:
            continue
        key, value = line[2:].split(":", 1)
        header[key.strip().lower()] = value.strip()
    return header


def check_header(meta):
    main = ROOT / meta["main"]
    if not main.is_file():
        fail("main file is missing: " + meta["main"])

    header = read_header(main)
    for key in HEADER_KEYS:
        if header.get(key) and header[key] != str(meta.get(key)):
            print("warning: " + meta["main"] + " says " + key + " = "
                  + header[key] + ", metadata.json says " + str(meta.get(key)),
                  file=sys.stderr)


def collect_files():
    entries = []
    for name in ROOT_FILES:
        path = ROOT / name
        if path.is_file():
            entries.append(path)

    for folder in PACKAGE_DIRS:
        base = ROOT / folder
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            relative = path.relative_to(ROOT)
            if any(part.startswith(".") for part in relative.parts):
                continue
            entries.append(path)

    return entries


def build(meta):
    files = collect_files()
    if len(files) > MAX_FILES:
        fail("a package can hold at most " + str(MAX_FILES) + " files")

    total = sum(path.stat().st_size for path in files)
    if total > MAX_BYTES:
        fail("a package can hold at most 64 MB of files")

    DIST.mkdir(exist_ok=True)
    target = DIST / (meta["id"] + "-" + meta["version"] + ".zip")
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path in files:
            archive.write(path, path.relative_to(ROOT).as_posix())

    size_kb = target.stat().st_size / 1024
    print("built " + str(target.relative_to(ROOT))
          + "  (" + str(len(files)) + " files, " + str(round(size_kb, 1)) + " KB)")


def main():
    meta = load_metadata()
    check_header(meta)
    build(meta)
    print("")
    print("Install: drag the zip onto the Eaglercraft 26.3 window, or open")
    print("Mods -> Import mod -> Choose a .zip or .lua file...")


if __name__ == "__main__":
    main()
