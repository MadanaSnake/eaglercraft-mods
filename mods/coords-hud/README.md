# Coords HUD

Coordinates, FPS, biome and facing in a corner of the screen. A small reference mod for
the Zeus API, and the worked example for this repo.

## What it does

- Panel in any corner, 1x-3x scale (shrinks automatically to fit narrow screens)
- Coordinates + facing always shown; FPS and biome behind toggles
- `/coords` toggles, `/coords on|off` sets, `/coords last` prints your last sampled position
- `N` toggles it, rebindable in the mod settings
- Samples your position every 5 seconds and keeps it across reloads

## Install

`make build MOD=coords-hud` → `dist/coords-hud-0.1.0.zip`, then drag it onto Eaglercraft
26.3 (or **Mods → Import mod**).

## Source map

- `main.lua` — settings, HUD panel, command, keybind, timer
- `lib/format.lua` — text helpers, loaded with `require("lib.format")`
