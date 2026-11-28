#!/usr/bin/env python3
"""Build every mod in mods/ into a zip the game can install.

Each folder in mods/ is one mod package: metadata.json, main.lua, and
optionally lib/, assets/ and icon.png. The zip for a mod has metadata.json at
its root, which is what Eaglercraft expects when you drag it onto the game.

    python3 scripts/build.py              # every mod
    python3 scripts/build.py coords-hud   # just one
    python3 scripts/build.py --list

Folders whose name starts with _ or . are skipped (see mods/_template).
Requires Python 3.8+, no third-party packages.
"""

import json
import re
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODS = ROOT / "mods"
DIST = ROOT / "dist"

ID_RE = re.compile(r"^[a-z0-9](?:[a-z0-9_-]{0,62}[a-z0-9])?$")
MAX_FILES = 4096
MAX_BYTES = 64 * 1024 * 1024
HEADER_KEYS = ("name", "id", "version")


class BuildError(Exception):
    pass


def fail(message):
    print("error: " + message, file=sys.stderr)
    raise SystemExit(1)


def mod_dirs():
    if not MODS.is_dir():
        fail("no mods/ folder next to scripts/")
    return sorted(
        path for path in MODS.iterdir()
        if path.is_dir() and not path.name.startswith(("_", "."))
    )


def read_header(path):
    """Read the -- key: value comment lines at the top of a .lua file."""
    header = {}
    for line in path.read_text(encoding="utf-8").splitlines()[:10]:
        if not line.startswith("--") or ":" not in line:
            continue
        key, value = line[2:].split(":", 1)
        header[key.strip().lower()] = value.strip()
    return header


def load_mod(mod_dir):
    meta_path = mod_dir / "metadata.json"
    if not meta_path.is_file():
        raise BuildError(mod_dir.name + ": metadata.json is missing")

    try:
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        raise BuildError(mod_dir.name + ": metadata.json is not valid JSON: " + str(error))

    for field in ("id", "name", "version"):
        if not meta.get(field):
            raise BuildError(mod_dir.name + ": metadata.json needs a " + field)

    if not ID_RE.match(meta["id"]):
        raise BuildError(mod_dir.name + ": id must be 1-64 characters of a-z, 0-9, "
                         "- and _, starting and ending with a letter or number: "
                         + meta["id"])

    meta.setdefault("main", "main.lua")
    main = mod_dir / meta["main"]
    if not main.is_file():
        raise BuildError(mod_dir.name + ": main file is missing: " + meta["main"])

    header = read_header(main)
    for key in HEADER_KEYS:
        if header.get(key) and header[key] != str(meta.get(key)):
            print("warning: " + mod_dir.name + "/" + meta["main"] + " says "
                  + key + " = " + header[key] + ", metadata.json says "
                  + str(meta.get(key)), file=sys.stderr)

    return meta


def collect(mod_dir):
    """Every file that belongs in the package, metadata.json first."""
    files = []
    for path in sorted(mod_dir.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(mod_dir)
        if relative.name in ("README.md", "LICENSE.md"):
            continue
        if any(part.startswith(".") or part == "__pycache__" for part in relative.parts):
            continue
        files.append(path)
    return files


def build_mod(mod_dir, meta):
    files = collect(mod_dir)
    if len(files) > MAX_FILES:
        raise BuildError(meta["id"] + ": a package can hold at most "
                         + str(MAX_FILES) + " files")

    total = sum(path.stat().st_size for path in files)
    if total > MAX_BYTES:
        raise BuildError(meta["id"] + ": a package can hold at most 64 MB of files")

    DIST.mkdir(exist_ok=True)
    target = DIST / (meta["id"] + "-" + meta["version"] + ".zip")
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path in files:
            archive.write(path, path.relative_to(mod_dir).as_posix())

    size_kb = round(target.stat().st_size / 1024, 1)
    print("  " + mod_dir.name.ljust(20) + " -> " + str(target.relative_to(ROOT))
          + "  (" + str(len(files)) + " files, " + str(size_kb) + " KB)")
    return target


def main(argv):
    if "--list" in argv:
        for mod_dir in mod_dirs():
            try:
                meta = load_mod(mod_dir)
            except BuildError as error:
                print("broken  " + str(error))
                continue
            print(meta["id"].ljust(20) + meta["version"].ljust(10) + meta["name"])
        return 0

    wanted = [arg for arg in argv if not arg.startswith("-")]
    chosen = mod_dirs()
    if wanted:
        by_id = {}
        for mod_dir in chosen:
            try:
                by_id[load_mod(mod_dir)["id"]] = mod_dir
            except BuildError:
                pass
        missing = [mod_id for mod_id in wanted if mod_id not in by_id]
        if missing:
            fail("no mod with id " + ", ".join(missing) + " (try --list)")
        chosen = [by_id[mod_id] for mod_id in wanted]

    if not chosen:
        fail("no mods found in mods/")

    loaded = []
    seen = {}
    for mod_dir in chosen:
        try:
            meta = load_mod(mod_dir)
        except BuildError as error:
            fail(str(error))
        if meta["id"] in seen:
            fail("id " + meta["id"] + " is used by both " + seen[meta["id"]]
                 + " and " + mod_dir.name)
        seen[meta["id"]] = mod_dir.name
        loaded.append((mod_dir, meta))

    print("building " + str(len(loaded)) + " mod(s):")
    for mod_dir, meta in loaded:
        try:
            build_mod(mod_dir, meta)
        except BuildError as error:
            fail(str(error))

    print("")
    print("Install: drag a zip onto the Eaglercraft 26.3 window, or open")
    print("Mods -> Import mod -> Choose a .zip or .lua file...")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
