# Mod Menu

A central menu for compatible Lua HUD mods. Adds a pause-menu button and an import button, and exposes a small API so other mods can register settings pages.

## Install

- **Release zip:** [hud_manager-1.1.1.zip](https://github.com/MadanaSnake/eaglercraft-mods/releases/latest/download/hud_manager-1.1.1.zip) - drag it onto Eaglercraft 26.3, or open **Mods -> Import mod**.
- **Single file:** [main.lua](https://raw.githubusercontent.com/MadanaSnake/eaglercraft-mods/main/mods/mod-menu/main.lua) - drag the `.lua` onto the game.
- **Local build:** `make build MOD=hud_manager`, then install `dist/hud_manager-1.1.1.zip`.

## Controls

- Press `M`, use `/hm`, or click the button below **Save and Quit** to open the menu.
- Use **Import** in the menu to install a mod from a `.zip` or `.lua` file.
- Other HUD mods can register with the public API; this mod is optional for them.

Requires Eaglercraft 26.2 or 26.3.
