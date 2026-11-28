-- name: Coords HUD
-- id: coords-hud
-- version: 0.1.0
-- author: Madana
-- description: Coordinates, FPS, biome and facing in a corner panel.

-- Zeus runs main.lua once when the mod loads, then only calls the functions
-- you registered below. Lua 5.4, one Lua world per mod.

local fmt = require("lib.format")

-- Settings ---------------------------------------------------------------

-- Zeus builds the settings page (Mods -> this mod -> Settings) from these.
-- Read them like fields: settings.enabled, settings.scale, ...

settings.toggle("enabled", {
  label = "Show panel",
  default = true,
  description = "Draw the info panel on the HUD",
})

settings.toggle("showFps", { label = "Show FPS", default = true })
settings.toggle("showBiome", { label = "Show biome", default = false })

settings.choice("corner", {
  label = "Corner",
  options = { "top-left", "top-right", "bottom-left", "bottom-right" },
  default = "top-left",
})

settings.slider("scale", {
  label = "Scale",
  min = 1,
  max = 3,
  step = 0.5,
  default = 1,
})

settings.color("textColor", {
  label = "Text color",
  default = "#FFFFFF",
  description = "Color of the panel text",
})

-- Panel ------------------------------------------------------------------

local PAD = 4

-- Runs every frame, so keep it cheap and guard everything that needs a world.
local function collectLines()
  if not player.exists() then
    return nil
  end

  local x, y, z = player.pos()
  local lines = { fmt.position(x, y, z, player.facing()) }

  if settings.showFps then
    lines[#lines + 1] = "FPS " .. string.format("%.0f", game.fps())
  end

  if settings.showBiome then
    local biome = player.biome()
    if biome then
      lines[#lines + 1] = fmt.biome(biome)
    end
  end

  return lines
end

local function panelSize(ctx, lines)
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, ctx:textWidth(line))
  end
  local lineHeight = ctx:fontHeight() + 1
  return width, lineHeight * #lines, lineHeight
end

-- Works on the whole panel box, padding included, so a scaled panel still
-- ends PAD pixels away from the screen edge.
local function panelOrigin(ctx, corner, boxWidth, boxHeight, scale)
  local x, y = PAD, PAD

  if corner == "top-right" or corner == "bottom-right" then
    x = ctx.width - boxWidth * scale - PAD
  end
  if corner == "bottom-left" or corner == "bottom-right" then
    y = ctx.height - boxHeight * scale - PAD
  end

  return x, y
end

-- Never draw wider than the screen: shrink instead of overflowing.
local function fitScale(ctx, boxWidth, boxHeight, wanted)
  local maxScale = math.min(
    (ctx.width - PAD * 2) / boxWidth,
    (ctx.height - PAD * 2) / boxHeight
  )
  return math.min(wanted, maxScale)
end

local function drawPanel(ctx)
  if not settings.enabled then
    return
  end

  local lines = collectLines()
  if not lines then
    return
  end

  local width, height, lineHeight = panelSize(ctx, lines)
  local boxWidth, boxHeight = width + PAD * 2, height + PAD * 2
  local scale = fitScale(ctx, boxWidth, boxHeight, settings.scale)
  local x, y = panelOrigin(ctx, settings.corner, boxWidth, boxHeight, scale)

  ctx:push()
  ctx:translate(x, y)
  ctx:scale(scale)
  ctx:rect(0, 0, boxWidth, boxHeight, util.alpha(0x000000, 0.35))
  for index, line in ipairs(lines) do
    ctx:text(line, PAD, PAD + (index - 1) * lineHeight, settings.textColor)
  end
  ctx:pop()
end

hud.add("coords", drawPanel)

-- Commands and keybind ---------------------------------------------------

local function setEnabled(on)
  settings.enabled = on
  mod.save()
  chat.print("Coords HUD: " .. (on and "on" or "off"))
end

commands.register("coords", function(args)
  local action = string.lower(args[1] or "")

  if action == "on" or action == "off" then
    setEnabled(action == "on")
  elseif action == "last" then
    local last = storage.lastPos
    if last then
      chat.print(string.format("Last seen at %.1f, %.1f, %.1f", last.x, last.y, last.z))
    else
      chat.print("No position recorded yet")
    end
  else
    setEnabled(not settings.enabled)
  end
end, "Toggle the coords panel, /coords on|off|last")

keys.bind({
  id = "toggle",
  label = "Toggle coords panel",
  default = "n",
  description = "Shows or hides the info panel",
  onPress = function()
    setEnabled(not settings.enabled)
  end,
})

-- Remember where we were ------------------------------------------------

-- storage is a saved table. Give every field a default with "or".
timer.every(5, function()
  if not player.exists() then
    return
  end

  local x, y, z = player.pos()
  storage.lastPos = {
    x = util.round(x, 1),
    y = util.round(y, 1),
    z = util.round(z, 1),
  }
end)

on("world_join", function()
  storage.joins = (storage.joins or 0) + 1
  mod.log("World joined " .. tostring(storage.joins) .. " time(s)")
end)

-- Saved every 15 seconds anyway, but this makes the last change stick.
on("unload", function()
  mod.save()
end)
