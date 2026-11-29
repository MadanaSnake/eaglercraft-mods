# Eaglercraft mods

All of my [Eaglercraft](https://eaglercraft.com) mods in one repo, built on the **Zeus**
mod API for game versions **26.2 / 26.3**. Each mod lives in its own folder under `mods/`
and builds into its own installable zip, so you can download just the mods you want.

## Download

There are two ways to get a mod:

- **With a link** - use the **zip** link in the table below. The link always points at the
  newest release.
- **Locally** - clone this repo and run `make build`; every zip is written to `dist/`.

To install, drag a `.zip` or single `.lua` onto the Eaglercraft 26.3 window, or open
**Mods -> Import mod -> Choose a .zip or .lua file...**. Mods are client-side: they change
what you see and can add client commands, but other players and the server do not see them.

## Mods

| Mod | Version | Download | What it does |
| --- | --- | --- | --- |
| [Coords, Biome & Compass](mods/coords-hud) | 1.5.1 | [zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/ccb_hud-1.5.1.zip) - [lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/coords-hud/main.lua) | Coordinates, biome and a scrolling compass HUD with drag-and-drop placement and `/ccb` commands |
| [Durability Guard](mods/durability-guard) | 2.1.0 | [zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/durability_guard-2.1.0.zip) - [lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/durability-guard/main.lua) | Armor and held-item durability warning HUD left of the hotbar |
| [Target & Player Healthbar HUD](mods/healthbar-hud) | 1.1.5 | [zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/healthbar_hud-1.1.5.zip) - [lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/healthbar-hud/main.lua) | Target and self healthbars with damage trails, popups and `/hb` commands |
| [Mod Menu](mods/mod-menu) | 1.1.1 | [zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/hud_manager-1.1.1.zip) - [lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/mod-menu/main.lua) | Central menu, import button and settings panel for compatible HUD mods |
| [Smooth Zoom](mods/smooth-zoom) | 2.3.0 | [zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/smooth_zoom-2.3.0.zip) - [lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/smooth-zoom/main.lua) | Hold C to zoom with smooth easing, presets and scroll adjustment |
| [Waypoints](mods/waypoints) | 1.5.0 | [zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/waypoints-1.5.0.zip) - [lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/waypoints/main.lua) | Point and area waypoints, folders, beams and a paged manager |

**Mod Menu** is optional. The HUD mods work on their own, but install it if you want one
place to open their settings.

All downloads are also on the [Releases](../../releases) page.

## Build locally

```bash
git clone https://github.com/MadanaSnake/eaglercraft-mods.git
cd eaglercraft-mods
make build                 # every mod -> dist/<id>-<version>.zip
make build MOD=ccb_hud     # just one (uses the mod id)
make list                  # ids, versions, names
make clean
```

Only Python 3 is needed. Each zip has `metadata.json` at its root, which is what the game
looks for ([packaging docs](https://eaglercraft.com/docs/modding/packaging)). The build
checks every id, version, main file and package limit, and refuses duplicate ids.

## Add a mod

```bash
cp -r mods/_template mods/my-mod
```

Then in `mods/my-mod/`:

- `metadata.json` - pick a unique `id` (lowercase, `-`/`_`) and keep it forever: it is how
  updates are recognised and how other mods find yours.
- `main.lua` - your code; keep the `-- name:` / `-- id:` / `-- version:` header in sync,
  since that is all a single-file `.lua` import reads.
- Optional: `lib/` (`require("lib.helpers")`), `assets/`, `icon.png` (square, 64x64).

`make build MOD=my-mod`, drag the zip onto the game. Folders starting with `_` are skipped,
so the template never ends up in `dist/`.

## Layout

```
mods/coords-hud/        Center-Top Coords, Biome & Compass
mods/durability-guard/  Durability Guard
mods/healthbar-hud/     Target & Player Healthbar HUD
mods/mod-menu/          Mod Menu (hud_manager)
mods/smooth-zoom/       Smooth Zoom
mods/waypoints/         Waypoints
mods/_template/         copy this to start a new mod
scripts/build.py        packages every mod, validates metadata
dist/                   build output (gitignored)
```

## Release

```bash
git tag v1.0.0
git push origin v1.0.0
```

`.github/workflows/release.yml` builds every mod and attaches all zips to the GitHub
release, so the download links above always point at the complete current set.

## Notes

- Mods run on your client only: other players never see what yours draws, and the server
  does not know it exists. Follow server rules about client mods.
- Blocks, items and mobs added by mods only work in your own worlds.
- Mods, settings and saved data live in the browser, per site, and are not cloud-saved.

## License

MIT, see [LICENSE](LICENSE).
