# Eaglercraft mods

All of my [Eaglercraft](https://eaglercraft.com) mods in one repo, built on the **Zeus**
mod API (game versions 26.2 / 26.3). Each mod is its own folder under `mods/` and builds
into its own installable zip — the game installs one zip per mod, so a monorepo costs
nothing at install time.

## Mods

| Mod | What it does |
| --- | --- |
| [coords-hud](mods/coords-hud) | Coordinates, FPS, biome and facing in a corner panel, `/coords` command, keybind |
| [_template](mods/_template) | Starting point for a new mod (not built) |

Install: grab a zip from [Releases](../../releases) and drag it onto the game window, or
open **Mods → Import mod → Choose a .zip or .lua file...**.

## Build

```bash
make build                 # every mod  -> dist/<id>-<version>.zip
make build MOD=coords-hud  # just one
make list                  # ids, versions, names
make clean
```

Only Python 3 is needed. Each zip has `metadata.json` at its root, which is what the game
looks for ([packaging docs](https://eaglercraft.com/docs/modding/packaging)). The build
checks every id, version, main file and the package limits, and refuses duplicate ids.

## Add a mod

```bash
cp -r mods/_template mods/my-mod
```

Then in `mods/my-mod/`:

- `metadata.json` — pick a unique `id` (lowercase, `-`/`_`) and keep it forever: it is how
  updates are recognised and how other mods find yours.
- `main.lua` — your code; keep the `-- name:` / `-- id:` / `-- version:` header in sync,
  since that is all a single-file `.lua` import reads.
- Optional: `lib/` (`require("lib.helpers")`), `assets/`, `icon.png` (square, 64x64).

`make build MOD=my-mod`, drag the zip onto the game. Folders starting with `_` are skipped,
so the template never ends up in `dist/`.

## Layout

```
mods/coords-hud/       one mod: metadata.json, main.lua, lib/, icon.png
mods/_template/        copy this to start a mod
scripts/build.py       packages every mod, validates metadata
dist/                  build output (gitignored)
```

## Develop

Two loops:

- **In game** — Mods → your mod → **Edit code** → **Save & reload**. Fast, but those edits
  live in browser storage, not in this repo.
- **In an editor** — change the Lua, `make build MOD=<id>`, drag the new zip onto the game.
  Same `id`, so it replaces the installed copy and keeps settings and saved data.

Errors go to **Mods → your mod → Log** with file and line; a broken function does not crash
the game, and 30 errors in a minute stops the mod.

## Release

```bash
git tag v0.1.0
git push origin v0.1.0
```

`.github/workflows/release.yml` builds every mod and attaches all zips to the GitHub
release, so players can download just the mod they want.

## Notes

- Mods run on your client only: other players never see what yours draws, and the server
  does not know it exists. Follow server rules about client mods.
- Blocks, items and mobs added by mods only work in your own worlds.
- Mods, settings and saved data live in the browser, per site, and are not cloud-saved.

## License

MIT, see [LICENSE](LICENSE).
