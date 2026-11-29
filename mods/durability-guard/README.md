# Durability Guard

Shows armor and held-item durability left of the hotbar, with a configurable warning threshold, sound alert, percentage or bar style, and drag-and-drop or click-to-move positioning.

## Install

- **Release zip:** [durability_guard-2.1.0.zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/durability_guard-2.1.0.zip) - drag it onto Eaglercraft 26.3, or open **Mods -> Import mod**.
- **Single file:** [main.lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/durability-guard/main.lua) - drag the `.lua` onto the game.
- **Local build:** `make build MOD=durability_guard`, then install `dist/durability_guard-2.1.0.zip`.

## Controls

- `/dg ui` opens the position and style editor.
- `/dg pos LH|CT|RT`, `/dg xy <x> <y>`, `/dg scale <50-150>` and `/dg style percent|bars|both` set placement and appearance.
- `/dg reset` restores defaults; `/durability` prints the current status.
- Drag the HUD or use click-to-move from the editor.

Requires Eaglercraft 26.2 or 26.3.
