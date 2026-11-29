-- name: Durability Guard
-- id: durability_guard
-- version: 2.1.0
-- author: MadanaSnake
-- description: Armor and held item durability, placed left of the hotbar, with drag & drop, click to move, custom XYZ and percentage or bar style.

local VERSION = "2.1.0"

settings.toggle("enabled", {
  label = "Enabled",
  default = true,
  description = "Show durability and warnings.",
})

settings.toggle("showArmor", {
  label = "Armor",
  default = true,
  description = "Show armor durability.",
})

settings.toggle("showHeld", {
  label = "Held item",
  default = true,
  description = "Show the held item's durability.",
})

settings.toggle("hideAtFull", {
  label = "Hide when full",
  default = true,
  description = "Only show gear that is damaged.",
})

settings.choice("display", {
  label = "Style",
  default = "Percentage",
  options = { "Percentage", "Bars", "Both" },
  description = "Percentage above the item, healthbar-style bar, or both.",
})

settings.slider("warnAt", {
  label = "Warn at",
  min = 1,
  max = 50,
  step = 1,
  default = 15,
  description = "Warning percentage.",
})

settings.toggle("sound", {
  label = "Warning sound",
  default = true,
  description = "Play a sound with the warning.",
})

local warned = {}

local function durability(item)
  if type(item) ~= "table" then return nil end
  local maxDamage = tonumber(item.maxDamage)
  if not maxDamage or maxDamage <= 0 then return nil end
  local left = maxDamage - (tonumber(item.damage) or 0)
  if left < 0 then left = 0 end
  return left / maxDamage
end

local function gear()
  local armor = {}
  local held = nil
  if not player.exists() then return armor, held end

  local bySlot = {}
  for _, item in ipairs(player.inventory() or {}) do
    bySlot[tonumber(item.slot) or 0] = item
  end

  for _, slot in ipairs({ 40, 39, 38, 37 }) do
    local item = bySlot[slot]
    local frac = durability(item)
    if frac then armor[#armor + 1] = { item = item, frac = frac, slot = slot } end
  end

  local item = player.heldItem()
  local frac = durability(item)
  if frac then held = { item = item, frac = frac, slot = "held" } end
  return armor, held
end

local function demoGear()
  return {
    { item = { id = "minecraft:iron_helmet", name = "Iron Helmet" }, frac = 0.62, slot = 40 },
    { item = { id = "minecraft:iron_chestplate", name = "Iron Chestplate" }, frac = 0.35, slot = 39 },
    { item = { id = "minecraft:iron_leggings", name = "Iron Leggings" }, frac = 0.90, slot = 38 },
  }, { item = { id = "minecraft:iron_pickaxe", name = "Iron Pickaxe" }, frac = 0.80, slot = "held" }
end

local function getDisplay()
  local d = settings.display
  if d == "Bars" or d == "Both" then return d end
  return "Percentage"
end

local function getScalePct()
  return math.max(50, math.min(150, tonumber(storage.scalePct) or 100))
end

local function getPos()
  local p = storage.pos
  if p == "CT" or p == "RT" or p == "CUSTOM" then return p end
  return "LH"
end

local function barColor(frac)
  if frac > 0.5 then return "#FF55FF55" end
  if frac > 0.25 then return "#FFFFFF55" end
  return "#FFFF5555"
end

local lastScreenW, lastScreenH = 854, 480
local moveMode, isDragging = nil, false
local dragOffsetX, dragOffsetY = 0, 0

local hudLayout = {
  boxW = 0, boxH = 0, scale = 1, scaledW = 0, scaledH = 0,
  drawX = 0, drawY = 0, armor = {}, held = nil,
}

local function allFull(armor, held)
  for _, piece in ipairs(armor) do
    if piece.frac < 0.999 then return false end
  end
  if held and held.frac < 0.999 then return false end
  return true
end

local function computeLayout(sw, sh, armor, held)
  local display = getDisplay()
  local count = #armor + (held and 1 or 0)
  local pad = 3
  local cellW = 24
  local boxW = pad * 2 + count * cellW - 4
  local textH = (display ~= "Bars") and 9 or 0
  local barH = (display ~= "Percentage") and 2 or 0
  local boxH = pad * 2 + textH + 16 + barH
  local scale = getScalePct() * 0.01
  local scaledW, scaledH = boxW * scale, boxH * scale

  local pos = getPos()
  local hotbarW = 182
  local x, y
  if pos == "CUSTOM" and storage.customX and storage.customY then
    x, y = storage.customX, storage.customY
  elseif pos == "CT" then
    x = (sw - scaledW) * 0.5
    y = sh - 22 - scaledH - 2
  elseif pos == "RT" then
    x = (sw + hotbarW) * 0.5 + 4
    y = sh - 22 - scaledH - 2
  else
    x = (sw - hotbarW) * 0.5 - scaledW - 4
    y = sh - 22 - scaledH - 2
  end

  x = math.max(0, math.min(sw - scaledW, math.floor(x + 0.5)))
  y = math.max(0, math.min(sh - scaledH, math.floor(y + 0.5)))

  hudLayout.boxW = boxW
  hudLayout.boxH = boxH
  hudLayout.scale = scale
  hudLayout.scaledW = scaledW
  hudLayout.scaledH = scaledH
  hudLayout.drawX = x
  hudLayout.drawY = y
  hudLayout.armor = armor
  hudLayout.held = held
  return hudLayout
end

local function drawPanel(ctx, layout, isPreview)
  local display = getDisplay()
  local pad = 3
  local textH = (display ~= "Bars") and 9 or 0

  ctx:push()
  ctx:translate(layout.drawX, layout.drawY)
  ctx:scale(layout.scale)

  local ix = pad
  local function cell(piece)
    local color = barColor(piece.frac)
    if display ~= "Bars" then
      local text = math.floor(piece.frac * 100 + 0.5) .. "%"
      local ts = 0.75
      local tw = ctx:textWidth(text) * ts
      local tx = ix + 4 + math.floor((16 - tw) * 0.5)
      ctx:push()
      ctx:translate(tx, pad)
      ctx:scale(ts)
      ctx:text(text, 0, 0, color, true)
      ctx:pop()
    end
    ctx:item(piece.item.id, ix + 4, pad + textH)
    if display ~= "Percentage" then
      ctx:rect(ix + 4, pad + textH + 17, 16, 2, "#80000000")
      local width = math.max(1, math.floor(16 * piece.frac + 0.5))
      ctx:rect(ix + 4, pad + textH + 17, width, 2, color)
    end
    ix = ix + 24
  end
  for _, piece in ipairs(layout.armor) do cell(piece) end
  if layout.held then cell(layout.held) end

  if isPreview then
    local bCol = isDragging and "#FF55FF55" or (moveMode and "#FFFFFF55" or "#CC55AAFF")
    ctx:rect(0, 0, layout.boxW, 1, bCol)
    ctx:rect(0, layout.boxH - 1, layout.boxW, 1, bCol)
    ctx:rect(0, 0, 1, layout.boxH, bCol)
    ctx:rect(layout.boxW - 1, 0, 1, layout.boxH, bCol)
  end
  ctx:pop()
end

local function drawHud(ctx, isPreview)
  lastScreenW, lastScreenH = ctx.width, ctx.height
  local armor, held = gear()
  if isPreview and #armor == 0 and not held then
    armor, held = demoGear()
  end

  if not isPreview then
    if settings.enabled == false then return end
    if settings.showArmor == false then armor = {} end
    if settings.showHeld == false then held = nil end
    if #armor == 0 and not held then return end
    if settings.hideAtFull ~= false and allFull(armor, held) then return end
  end

  local layout = computeLayout(ctx.width, ctx.height, armor, held)
  drawPanel(ctx, layout, isPreview)
end

local function setCustomXY(nx, ny)
  storage.pos = "CUSTOM"
  storage.customX = math.max(0, math.min(math.floor(lastScreenW - hudLayout.scaledW), math.floor(nx + 0.5)))
  storage.customY = math.max(0, math.min(math.floor(lastScreenH - hudLayout.scaledH), math.floor(ny + 0.5)))
end

local function resetDefaults()
  storage.pos = nil
  storage.customX = nil
  storage.customY = nil
  storage.scalePct = nil
  settings.reset("display")
  moveMode = nil
  isDragging = false
end

on("mouse_click", function(e)
  if isDragging and e and e.action == "release" then
    isDragging = false
  end
end)

local editorScreen
local advancedScreen

advancedScreen = ui.screen({
  title = "Durability Guard XYZ",
  init = function(s)
    local maxX = math.max(0, math.floor(lastScreenW - hudLayout.scaledW))
    local maxY = math.max(0, math.floor(lastScreenH - hudLayout.scaledH))
    local curX, curY = hudLayout.drawX, hudLayout.drawY

    s:label({
      text = string.format("Pos: %s (%d, %d)  |  Scale: %d%%", getPos(), curX, curY, getScalePct()),
      centered = true
    })

    s:slider({
      label = "HUD Scale (%)",
      min = 50,
      max = 150,
      default = getScalePct(),
      onChange = function(val)
        storage.scalePct = math.floor(val + 0.5)
      end
    })

    s:slider({
      label = "Custom Screen X",
      min = 0,
      max = math.max(1, maxX),
      default = math.min(curX, math.max(1, maxX)),
      onChange = function(val)
        setCustomXY(val, storage.customY or curY)
      end
    })

    s:slider({
      label = "Custom Screen Y",
      min = 0,
      max = math.max(1, maxY),
      default = math.min(curY, math.max(1, maxY)),
      onChange = function(val)
        setCustomXY(storage.customX or curX, val)
      end
    })

    s:button({
      text = "Nudge X: -1px  (Current: " .. curX .. ")",
      onClick = function() setCustomXY(hudLayout.drawX - 1, hudLayout.drawY); s:rebuild() end
    })
    s:button({
      text = "Nudge X: +1px  (Current: " .. curX .. ")",
      onClick = function() setCustomXY(hudLayout.drawX + 1, hudLayout.drawY); s:rebuild() end
    })
    s:button({
      text = "Nudge Y: -1px  (Current: " .. curY .. ")",
      onClick = function() setCustomXY(hudLayout.drawX, hudLayout.drawY - 1); s:rebuild() end
    })
    s:button({
      text = "Nudge Y: +1px  (Current: " .. curY .. ")",
      onClick = function() setCustomXY(hudLayout.drawX, hudLayout.drawY + 1); s:rebuild() end
    })

    s:button({
      text = "Style: " .. getDisplay() .. "  [Cycle]",
      onClick = function()
        local d = getDisplay()
        settings.display = (d == "Percentage" and "Bars") or (d == "Bars" and "Both") or "Percentage"
        s:rebuild()
      end
    })

    s:button({
      text = "< Back to Customizer",
      onClick = function() ui.open(editorScreen) end
    })
  end,
  render = function(_, ctx)
    lastScreenW, lastScreenH = ctx.width, ctx.height
    drawHud(ctx, true)
  end,
})

editorScreen = ui.screen({
  title = "Durability Guard Customizer",
  init = function(s)
    local pos = getPos()
    local posLabel = pos
    if pos == "CUSTOM" then
      posLabel = string.format("CUSTOM (%d, %d)", storage.customX or 0, storage.customY or 0)
    end
    s:label({
      text = "Pos: " .. posLabel .. "  |  Scale: " .. getScalePct() .. "%  |  Style: " .. getDisplay(),
      centered = true
    })

    if moveMode == "drag" then
      s:label({ text = "DRAG & DROP: grab the box and drag it anywhere!", centered = true })
      s:button({
        text = "Done Moving",
        onClick = function() moveMode = nil; isDragging = false; s:rebuild() end
      })
      return
    elseif moveMode == "click" then
      s:label({ text = "CLICK TO MOVE: click anywhere to place it!", centered = true })
      s:button({
        text = "Done Moving",
        onClick = function() moveMode = nil; isDragging = false; s:rebuild() end
      })
      return
    end

    s:button({
      text = "Drag & Drop",
      onClick = function() moveMode = "drag"; isDragging = false; s:rebuild() end
    })
    s:button({
      text = "Click to Move",
      onClick = function() moveMode = "click"; isDragging = false; s:rebuild() end
    })
    s:button({
      text = "Preset: " .. getPos() .. "  [Cycle LH -> CT -> RT]",
      onClick = function()
        local p = getPos()
        storage.pos = (p == "LH" and "CT") or (p == "CT" and "RT") or "LH"
        s:rebuild()
      end
    })
    s:button({
      text = "Style: " .. getDisplay() .. "  [Cycle]",
      onClick = function()
        local d = getDisplay()
        settings.display = (d == "Percentage" and "Bars") or (d == "Bars" and "Both") or "Percentage"
        s:rebuild()
      end
    })
    s:button({ text = "Advanced XYZ & Position...", onClick = function() ui.open(advancedScreen) end })
    s:button({ text = "Reset Defaults", onClick = function() resetDefaults(); s:rebuild() end })
    s:button({
      text = "< Back to Mod Menu",
      onClick = function()
        moveMode = nil
        isDragging = false
        if mods and type(mods.get) == "function" then
          local ok, mgr = pcall(mods.get, "hud_manager")
          if ok and type(mgr) == "table" and type(mgr.open) == "function" then
            mgr.open()
            return
          end
        end
        s:close()
      end
    })
  end,
  render = function(_, ctx, mouseX, mouseY)
    lastScreenW, lastScreenH = ctx.width, ctx.height
    if moveMode then
      ctx:rect(math.floor(ctx.width * 0.5), 0, 1, ctx.height, "#4455FF55")
    end
    if moveMode == "drag" and isDragging then
      setCustomXY(mouseX - dragOffsetX, mouseY - dragOffsetY)
    end
    drawHud(ctx, true)
  end,
  onClick = function(screen, x, y)
    if moveMode == "drag" then
      if isDragging then
        isDragging = false
        return true
      end
      local l = hudLayout
      if x >= l.drawX and x <= l.drawX + l.scaledW
        and y >= l.drawY and y <= l.drawY + l.scaledH then
        isDragging = true
        dragOffsetX = x - l.drawX
        dragOffsetY = y - l.drawY
        return true
      end
      return false
    elseif moveMode == "click" then
      setCustomXY(x - hudLayout.scaledW * 0.5, y - hudLayout.scaledH * 0.5)
      moveMode = nil
      screen:rebuild()
      return true
    end
    return false
  end,
  onClose = function()
    moveMode = nil
    isDragging = false
  end,
})

local function openEditor() ui.open(editorScreen) end

hud.add("durability_guard", function(ctx)
  drawHud(ctx, false)
end)

on("tick", function()
  if settings.enabled == false then return end

  local armor, held = gear()
  local threshold = (tonumber(settings.warnAt) or 15) / 100
  local seen = {}

  local function check(key, piece)
    if not piece then return end
    seen[key] = true
    if piece.frac < threshold then
      if not warned[key] then
        warned[key] = true
        chat.print(string.format("§e[Durability] %s at %d%%", piece.item.name or piece.item.id, math.floor(piece.frac * 100 + 0.5)))
        if settings.sound ~= false and sound and sound.play then
          pcall(sound.play, "entity.experience_orb.pickup", 1, 0.7)
        end
      end
    else
      warned[key] = nil
    end
  end

  for _, piece in ipairs(armor) do
    check(piece.slot .. ":" .. tostring(piece.item.id), piece)
  end
  if held then check("held:" .. tostring(held.item.id), held) end

  for key in pairs(warned) do
    if not seen[key] then warned[key] = nil end
  end
end)

local function printStatus()
  local armor, held = gear()
  if #armor == 0 and not held then
    chat.print("§7[Durability] nothing with durability equipped")
    return
  end
  for _, piece in ipairs(armor) do
    chat.print(string.format("§7%s: §f%d%%", piece.item.name, math.floor(piece.frac * 100 + 0.5)))
  end
  if held then
    chat.print(string.format("§7%s: §f%d%%", held.item.name, math.floor(held.frac * 100 + 0.5)))
  end
end

commands.register("dg", function(args)
  local sub = string.lower(args[1] or "")
  if sub == "" or sub == "ui" then
    openEditor()
  elseif sub == "pos" then
    local p = string.upper(args[2] or "")
    if p == "LH" or p == "CT" or p == "RT" then
      storage.pos = p
      chat.print("§a[Durability] position preset §f" .. p)
    else
      chat.print("§c[Durability] usage: /dg pos LH|CT|RT")
    end
  elseif sub == "xy" then
    local x, y = tonumber(args[2]), tonumber(args[3])
    if x and y then
      storage.pos = "CUSTOM"
      setCustomXY(x, y)
      chat.print(string.format("§a[Durability] position set to §f%d, %d", storage.customX, storage.customY))
    else
      chat.print("§c[Durability] usage: /dg xy <x> <y>")
    end
  elseif sub == "scale" then
    local pct = tonumber(args[2])
    if pct then
      storage.scalePct = math.max(50, math.min(150, math.floor(pct + 0.5)))
      chat.print("§a[Durability] scale set to §f" .. storage.scalePct .. "%")
    else
      chat.print("§c[Durability] usage: /dg scale <50-150>")
    end
  elseif sub == "style" then
    local style = string.lower(args[2] or "")
    if style == "percent" or style == "percentage" then
      settings.display = "Percentage"
    elseif style == "bars" or style == "bar" then
      settings.display = "Bars"
    elseif style == "both" then
      settings.display = "Both"
    else
      chat.print("§c[Durability] usage: /dg style percent|bars|both")
      return
    end
    chat.print("§a[Durability] style set to §f" .. getDisplay())
  elseif sub == "reset" then
    resetDefaults()
    chat.print("§a[Durability] HUD position and style reset")
  elseif sub == "status" then
    printStatus()
  else
    chat.print("§7[Durability] /dg ui | /dg pos LH|CT|RT | /dg xy <x> <y> | /dg scale <50-150> | /dg style percent|bars|both | /dg reset")
  end
end, "Durability Guard customizer")

commands.register("durability", printStatus, "Show durability")

mod.export = {
  hudManager = {
    id = "durability_guard",
    name = "Durability Guard",
    version = VERSION,
    description = "Armor and tool durability, left of the hotbar.",
    isEnabled = function() return settings.enabled ~= false end,
    setEnabled = function(value) settings.enabled = value == true end,
    openSettings = function() settings.open() end,
    openAdvanced = openEditor,
    reset = function()
      for _, key in ipairs({ "enabled", "showArmor", "showHeld", "hideAtFull", "display", "warnAt", "sound" }) do
        settings.reset(key)
      end
      resetDefaults()
      warned = {}
    end,
  },
}