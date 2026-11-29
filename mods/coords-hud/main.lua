-- name: Center-Top Coords, Biome & Compass
-- id: ccb_hud
-- version: 1.5.1
-- description: Zero-allocation HUD with Drag & Drop + Click-to-Move, Advanced XYZ & Position menu, biome detector, scrolling compass with side fade shadows, /ccb commands, and HUD Manager integration.

-- Mod menu fallback toggles (overridden by persistent `storage` once changed via /ccb or UI)
settings.toggle("enabled", { label = "Show HUD", default = true })
settings.toggle("showCompass", { label = "Show Compass", default = true })
settings.toggle("showCoords", { label = "Show Coordinates", default = true })
settings.toggle("showBiome", { label = "Show Biome", default = true })

-- Compass ticks & cardinal/intercardinal labels (Minecraft yaw: 0=S, 90=W, 180=N, 270=E)
local COMPASS_MARKS = {
    { deg = 0,   label = "S",  major = true },
    { deg = 15,  label = nil,  major = false },
    { deg = 30,  label = nil,  major = false },
    { deg = 45,  label = "SW", major = false },
    { deg = 60,  label = nil,  major = false },
    { deg = 75,  label = nil,  major = false },
    { deg = 90,  label = "W",  major = true },
    { deg = 105, label = nil,  major = false },
    { deg = 120, label = nil,  major = false },
    { deg = 135, label = "NW", major = false },
    { deg = 150, label = nil,  major = false },
    { deg = 165, label = nil,  major = false },
    { deg = 180, label = "N",  major = true, north = true },
    { deg = 195, label = nil,  major = false },
    { deg = 210, label = nil,  major = false },
    { deg = 225, label = "NE", major = false },
    { deg = 240, label = nil,  major = false },
    { deg = 255, label = nil,  major = false },
    { deg = 270, label = "E",  major = true },
    { deg = 285, label = nil,  major = false },
    { deg = 300, label = nil,  major = false },
    { deg = 315, label = "SE", major = false },
    { deg = 330, label = nil,  major = false },
    { deg = 345, label = nil,  major = false },
}

-- Precomputed 0..255 hex lookup table to avoid string.format allocations every frame
local HEX_BYTE = {}
for i = 0, 255 do
    HEX_BYTE[i] = string.format("%02X", i)
end

-- Precomputed 14-step quadratic fade shadow colors for the left/right compass edges
local FADE_STEPS = 14
local FADE_STEP_W = 2
local FADE_COLORS = {}
for i = 0, FADE_STEPS - 1 do
    local t = 1 - (i / FADE_STEPS)
    local a = math.floor(((t * t) * 0.85) * 255 + 0.5)
    FADE_COLORS[i] = "#" .. HEX_BYTE[a] .. "000000"
end

-- Runtime & cache state (reused across frames to prevent Lua GC stutter)
local lastBiomeRaw = nil
local cachedBiomeLine = "Biome: Unknown"
local biomeFlashFrames = 0

local cachedCoordKey = nil
local cachedCoordLines = {}

-- Editor interaction state: moveMode = nil | "drag" | "click"
local moveMode = nil
local isDragging = false
local dragOffsetX = 0
local dragOffsetY = 0
local lastScreenW = 480
local lastScreenH = 270
local openedFromManager = false

-- Reusable layout table populated in-place each frame (zero per-frame table allocation)
local hudLayout = {
    boxW = 172,
    boxH = 0,
    compH = 0,
    padY = 4,
    lineH = 10,
    scale = 1,
    scaledW = 172,
    scaledH = 0,
    drawX = 0,
    drawY = 6,
    showCompass = true,
    showBiome = true,
    coordLines = cachedCoordLines,
}

-- Persistent setting getters (prefer `storage` saved by /ccb or UI, fall back to mod settings)
local function getEnabled()
    if storage.enabled ~= nil then return storage.enabled end
    return settings.enabled
end

local function getShowCompass()
    if storage.showCompass ~= nil then return storage.showCompass end
    return settings.showCompass
end

local function getShowCoords()
    if storage.showCoords ~= nil then return storage.showCoords end
    return settings.showCoords
end

local function getShowBiome()
    if storage.showBiome ~= nil then return storage.showBiome end
    return settings.showBiome
end

local function getShowX()
    if storage.showX ~= nil then return storage.showX end
    return true
end

local function getShowY()
    if storage.showY ~= nil then return storage.showY end
    return true
end

local function getShowZ()
    if storage.showZ ~= nil then return storage.showZ end
    return true
end

local function getXyzLayout()
    return storage.xyzLayout == "stacked" and "stacked" or "inline"
end

local function getScalePct()
    local s = tonumber(storage.scalePct) or 100
    if s < 10 then s = 10 elseif s > 100 then s = 100 end
    return s
end

local function getPos()
    local p = storage.pos or "CT"
    if p ~= "CT" and p ~= "LT" and p ~= "RT" and p ~= "CUSTOM" then return "CT" end
    return p
end

-- Converts "minecraft:birch_forest" -> "Birch Forest"
local function formatBiome(raw)
    if not raw or raw == "" then return "Unknown" end
    local clean = raw:gsub("^minecraft:", ""):gsub("_", " ")
    return (clean:gsub("(%a)([%w']*)", function(a, b)
        return a:upper() .. b:lower()
    end))
end

-- Attaches an alpha (0.0..1.0) to a 6-char hex RGB string without string.format
local function withAlpha(hexRgb, alpha)
    local a = math.floor(alpha * 255 + 0.5)
    if a < 0 then a = 0 elseif a > 255 then a = 255 end
    return "#" .. HEX_BYTE[a] .. hexRgb
end

-- Updates cachedCoordLines in-place only when coordinates, axis toggles, or layout change
local function updateCoordLines(x, y, z)
    local sx = getShowX()
    local sy = getShowY()
    local sz = getShowZ()
    local stacked = (getXyzLayout() == "stacked")
    local key = string.format("%d,%d,%d,%s,%s,%s,%s", x, y, z, tostring(sx), tostring(sy), tostring(sz), tostring(stacked))
    if key == cachedCoordKey then return cachedCoordLines end

    cachedCoordKey = key
    for i = #cachedCoordLines, 1, -1 do
        cachedCoordLines[i] = nil
    end

    if stacked then
        if sx then cachedCoordLines[#cachedCoordLines + 1] = "X: " .. x end
        if sy then cachedCoordLines[#cachedCoordLines + 1] = "Y: " .. y end
        if sz then cachedCoordLines[#cachedCoordLines + 1] = "Z: " .. z end
    else
        local line = ""
        if sx then line = "X: " .. x end
        if sy then line = (line ~= "" and (line .. "  ") or "") .. "Y: " .. y end
        if sz then line = (line ~= "" and (line .. "  ") or "") .. "Z: " .. z end
        if line ~= "" then cachedCoordLines[1] = line end
    end

    return cachedCoordLines
end

-- Renders the scrolling compass strip with left/right edge fade shadows
local function drawCompass(ctx, compY, boxW, compH, yaw, accentHex)
    local centerX = boxW * 0.5
    local halfW = boxW * 0.5
    local fadeW = 28
    local pxPerDeg = 1.05
    local normYaw = yaw % 360

    ctx:rect(0, compY, boxW, compH, "#60000000")

    for _, m in ipairs(COMPASS_MARKS) do
        local diff = ((m.deg - normYaw + 540) % 360) - 180
        local x = centerX + (diff * pxPerDeg)
        local distFromEdge = halfW - math.abs(x - centerX)

        if distFromEdge > 2 then
            local alpha = distFromEdge / fadeW
            if alpha > 1 then alpha = 1 end

            if m.label then
                local tw = ctx:textWidth(m.label)
                local tx = math.floor(x - (tw * 0.5) + 0.5)
                if tx >= 2 and (tx + tw) <= (boxW - 2) then
                    local rgb = m.north and "FF6666" or (m.major and "FFFFFF" or "BBBBBB")
                    ctx:text(m.label, tx, compY + 3, withAlpha(rgb, alpha))
                end
            else
                local ix = math.floor(x + 0.5)
                if ix > 2 and ix < boxW - 2 then
                    ctx:rect(ix, compY + 5, 1, 4, withAlpha("888888", alpha * 0.75))
                end
            end
        end
    end

    -- Apply precomputed fade shadow gradients on both sides
    for i = 0, FADE_STEPS - 1 do
        local col = FADE_COLORS[i]
        ctx:rect(i * FADE_STEP_W, compY, FADE_STEP_W, compH, col)
        ctx:rect(boxW - ((i + 1) * FADE_STEP_W), compY, FADE_STEP_W, compH, col)
    end

    -- Center heading notch
    local cx = math.floor(centerX)
    ctx:rect(cx, compY, 1, 2, "#" .. accentHex)
    ctx:rect(cx, compY + compH - 2, 1, 2, "#" .. accentHex)
end

-- Computes HUD dimensions and screen coordinates into the reusable hudLayout table
local function computeHudRect(screenW, screenH)
    local showCompass = getShowCompass()
    local showCoords = getShowCoords()
    local showBiome = getShowBiome()

    local x, y, z = 0, 64, 0
    if player.exists() then
        x, y, z = player.blockPos()
    end

    local coordLines
    if showCoords then
        coordLines = updateCoordLines(x, y, z)
    else
        for i = #cachedCoordLines, 1, -1 do cachedCoordLines[i] = nil end
        cachedCoordKey = nil
        coordLines = cachedCoordLines
    end

    local boxW = 172
    local padY = 4
    local lineH = 10
    local compH = showCompass and 13 or 0
    local textLines = #coordLines + (showBiome and 1 or 0)
    local boxH = 1 + compH + (textLines > 0 and ((textLines * lineH) + (padY * 2)) or 0)

    local scale = getScalePct() * 0.01
    local scaledW = boxW * scale
    local scaledH = boxH * scale

    local marginX = 6
    local pos = getPos()
    local drawX, drawY

    if pos == "CUSTOM" and storage.customX ~= nil and storage.customY ~= nil then
        drawX = math.max(0, math.min(screenW - scaledW, storage.customX))
        drawY = math.max(0, math.min(screenH - scaledH, storage.customY))
    elseif pos == "LT" then
        drawX = marginX
        drawY = 26
    elseif pos == "RT" then
        drawX = screenW - scaledW - marginX
        drawY = 26
    else
        drawX = (screenW - scaledW) * 0.5
        drawY = 6
    end

    hudLayout.boxW = boxW
    hudLayout.boxH = boxH
    hudLayout.compH = compH
    hudLayout.padY = padY
    hudLayout.lineH = lineH
    hudLayout.scale = scale
    hudLayout.scaledW = scaledW
    hudLayout.scaledH = scaledH
    hudLayout.drawX = math.floor(drawX + 0.5)
    hudLayout.drawY = math.floor(drawY + 0.5)
    hudLayout.showCompass = showCompass
    hudLayout.showBiome = showBiome
    hudLayout.coordLines = coordLines
    return hudLayout
end

-- Main HUD renderer (used both in-game and as live preview inside editor screens)
local function drawHud(ctx, isPreview)
    if not isPreview and not getEnabled() then return end
    if not isPreview and not player.exists() then return end

    lastScreenW = ctx.width
    lastScreenH = ctx.height

    local layout = computeHudRect(ctx.width, ctx.height)
    if not layout.showCompass and #layout.coordLines == 0 and not layout.showBiome then return end

    local rawBiome = (player.exists() and player.biome()) or "plains"
    if rawBiome ~= lastBiomeRaw then
        if not isPreview and lastBiomeRaw ~= nil then
            biomeFlashFrames = 150
        end
        lastBiomeRaw = rawBiome
        cachedBiomeLine = "Biome: " .. formatBiome(rawBiome)
    end
    if not isPreview and biomeFlashFrames > 0 then
        biomeFlashFrames = biomeFlashFrames - 1
    end

    local accentHex = biomeFlashFrames > 0 and "55FF55" or "55AAFF"

    ctx:push()
    ctx:translate(layout.drawX, layout.drawY)
    ctx:scale(layout.scale)

    ctx:rect(0, 0, layout.boxW, layout.boxH, "#90000000")
    ctx:rect(0, 0, layout.boxW, 1, "#" .. accentHex)

    local curY = 1
    if layout.showCompass then
        local yaw = (player.exists() and player.yaw()) or 180
        drawCompass(ctx, curY, layout.boxW, layout.compH, yaw, accentHex)
        curY = curY + layout.compH
    end

    local textLines = #layout.coordLines + (layout.showBiome and 1 or 0)
    if textLines > 0 then
        curY = curY + layout.padY
        for i = 1, #layout.coordLines do
            local line = layout.coordLines[i]
            local lw = ctx:textWidth(line)
            ctx:text(line, math.floor((layout.boxW - lw) * 0.5), curY, "#FFFFFF")
            curY = curY + layout.lineH
        end
        if layout.showBiome then
            local bw = ctx:textWidth(cachedBiomeLine)
            local biomeColor = biomeFlashFrames > 0 and "#55FF55" or "#CCCCCC"
            ctx:text(cachedBiomeLine, math.floor((layout.boxW - bw) * 0.5), curY, biomeColor)
        end
    end

    if isPreview then
        local bCol = isDragging and "#FF55FF55" or (moveMode and "#FFFFFF55" or "#CC55AAFF")
        ctx:rect(0, 0, layout.boxW, 1, bCol)
        ctx:rect(0, layout.boxH - 1, layout.boxW, 1, bCol)
        ctx:rect(0, 0, 1, layout.boxH, bCol)
        ctx:rect(layout.boxW - 1, 0, 1, layout.boxH, bCol)
    end

    ctx:pop()
end

-- Clamps custom X/Y inside the current screen bounds
local function setCustomXY(nx, ny)
    local layout = computeHudRect(lastScreenW, lastScreenH)
    storage.pos = "CUSTOM"
    storage.customX = math.max(0, math.min(math.floor(lastScreenW - layout.scaledW), math.floor(nx + 0.5)))
    storage.customY = math.max(0, math.min(math.floor(lastScreenH - layout.scaledH), math.floor(ny + 0.5)))
end

-- Resets all persistent HUD preferences back to defaults
local function resetAllDefaults()
    storage.enabled = true
    storage.showCompass = true
    storage.showCoords = true
    storage.showBiome = true
    storage.showX = true
    storage.showY = true
    storage.showZ = true
    storage.xyzLayout = "inline"
    storage.scalePct = 100
    storage.pos = "CT"
    storage.customX = nil
    storage.customY = nil
    cachedCoordKey = nil
end

-- Release drag automatically when mouse button is released anywhere
on("mouse_click", function(e)
    if isDragging and e and e.action == "release" then
        isDragging = false
    end
end)

local editorScreen
local advancedScreen

-- Advanced XYZ & Position Menu (customizable X/Y pixels, scale slider, individual X/Y/Z toggles)
advancedScreen = ui.screen({
    title = "CCB Advanced XYZ & Position",
    init = function(s)
        local layout = computeHudRect(lastScreenW, lastScreenH)
        local maxX = math.max(0, math.floor(lastScreenW - layout.scaledW))
        local maxY = math.max(0, math.floor(lastScreenH - layout.scaledH))
        local curX = layout.drawX
        local curY = layout.drawY

        s:label({
            text = string.format("Pos: %s (%d, %d)  |  Scale: %d%%  |  XYZ: %s",
                getPos(), curX, curY, getScalePct(), getXyzLayout()),
            centered = true
        })

        -- Custom Scale Slider (10% - 100%)
        s:slider({
            label = "HUD Scale (%)",
            min = 10,
            max = 100,
            default = getScalePct(),
            onChange = function(val)
                storage.scalePct = math.floor(val + 0.5)
            end
        })

        -- Custom Screen X & Y Sliders
        s:slider({
            label = "Custom Screen X",
            min = 0,
            max = math.max(1, maxX),
            default = math.min(curX, math.max(1, maxX)),
            onChange = function(val)
                local cur = computeHudRect(lastScreenW, lastScreenH)
                setCustomXY(val, storage.customY or cur.drawY)
            end
        })

        s:slider({
            label = "Custom Screen Y",
            min = 0,
            max = math.max(1, maxY),
            default = math.min(curY, math.max(1, maxY)),
            onChange = function(val)
                local cur = computeHudRect(lastScreenW, lastScreenH)
                setCustomXY(storage.customX or cur.drawX, val)
            end
        })

        -- Fine 1px nudge buttons for X and Y
        s:button({
            text = "Nudge X:  -1px  (Current: " .. curX .. ")",
            onClick = function()
                setCustomXY(curX - 1, curY)
                s:rebuild()
            end
        })
        s:button({
            text = "Nudge X:  +1px  (Current: " .. curX .. ")",
            onClick = function()
                setCustomXY(curX + 1, curY)
                s:rebuild()
            end
        })
        s:button({
            text = "Nudge Y:  -1px  (Current: " .. curY .. ")",
            onClick = function()
                setCustomXY(curX, curY - 1)
                s:rebuild()
            end
        })
        s:button({
            text = "Nudge Y:  +1px  (Current: " .. curY .. ")",
            onClick = function()
                setCustomXY(curX, curY + 1)
                s:rebuild()
            end
        })

        -- Individual X / Y / Z Axis Toggles + Layout
        s:button({
            text = "Show X: " .. (getShowX() and "ON" or "OFF") .. "  [Toggle]",
            onClick = function()
                storage.showX = not getShowX()
                s:rebuild()
            end
        })
        s:button({
            text = "Show Y: " .. (getShowY() and "ON" or "OFF") .. "  [Toggle]",
            onClick = function()
                storage.showY = not getShowY()
                s:rebuild()
            end
        })
        s:button({
            text = "Show Z: " .. (getShowZ() and "ON" or "OFF") .. "  [Toggle]",
            onClick = function()
                storage.showZ = not getShowZ()
                s:rebuild()
            end
        })
        s:button({
            text = "XYZ Layout: " .. getXyzLayout() .. "  [Inline / Stacked]",
            onClick = function()
                storage.xyzLayout = (getXyzLayout() == "inline") and "stacked" or "inline"
                s:rebuild()
            end
        })

        s:button({
            text = "< Back to Customizer",
            onClick = function()
                ui.open(editorScreen)
            end
        })
    end,
    render = function(screen, ctx, mouseX, mouseY, delta)
        drawHud(ctx, true)
    end,
})

-- Main Visual Customizer Screen (/ccb ui)
editorScreen = ui.screen({
    title = "CCB HUD Customizer",
    init = function(s)
        local posLabel = getPos()
        if posLabel == "CUSTOM" then
            posLabel = string.format("CUSTOM (%d, %d)", storage.customX or 0, storage.customY or 0)
        end

        s:label({
            text = "Pos: " .. posLabel .. "  |  Scale: " .. getScalePct() .. "%  |  XYZ: " .. getXyzLayout(),
            centered = true
        })

        if moveMode == "drag" then
            s:label({ text = "DRAG & DROP: Grab the HUD box and drag it anywhere!", centered = true })
            s:button({
                text = "Done Moving",
                onClick = function()
                    moveMode = nil
                    isDragging = false
                    s:rebuild()
                end
            })
            return
        elseif moveMode == "click" then
            s:label({ text = "CLICK TO MOVE: Click anywhere on screen to place HUD!", centered = true })
            s:button({
                text = "Done Moving",
                onClick = function()
                    moveMode = nil
                    isDragging = false
                    s:rebuild()
                end
            })
            return
        end

        s:button({
            text = "Drag & Drop HUD",
            onClick = function()
                moveMode = "drag"
                isDragging = false
                s:rebuild()
            end
        })

        s:button({
            text = "Click to Move HUD",
            onClick = function()
                moveMode = "click"
                isDragging = false
                s:rebuild()
            end
        })

        s:button({
            text = "Preset: " .. getPos() .. "  [Cycle CT -> LT -> RT]",
            onClick = function()
                local p = getPos()
                storage.pos = (p == "CT" and "LT") or (p == "LT" and "RT") or "CT"
                s:rebuild()
            end
        })

        s:button({
            text = "Compass: " .. (getShowCompass() and "ON" or "OFF") .. "  [Toggle]",
            onClick = function()
                storage.showCompass = not getShowCompass()
                s:rebuild()
            end
        })

        s:button({
            text = "Coordinates: " .. (getShowCoords() and "ON" or "OFF") .. "  [Toggle]",
            onClick = function()
                storage.showCoords = not getShowCoords()
                s:rebuild()
            end
        })

        s:button({
            text = "Biome: " .. (getShowBiome() and "ON" or "OFF") .. "  [Toggle]",
            onClick = function()
                storage.showBiome = not getShowBiome()
                s:rebuild()
            end
        })

        s:button({
            text = "Advanced XYZ & Position...",
            onClick = function()
                ui.open(advancedScreen)
            end
        })

        s:button({
            text = "Reset Defaults",
            onClick = function()
                resetAllDefaults()
                s:rebuild()
            end
        })

        s:button({
            text = openedFromManager and "< Back to HUD Manager" or "Close",
            onClick = function()
                moveMode = nil
                isDragging = false
                if openedFromManager and mods and type(mods.get) == "function" then
                    local ok, mgr = pcall(mods.get, "hud_manager")
                    if ok and type(mgr) == "table" and type(mgr.open) == "function" then
                        openedFromManager = false
                        mgr.open()
                        return
                    end
                end
                openedFromManager = false
                s:close()
            end
        })
    end,
    render = function(screen, ctx, mouseX, mouseY, delta)
        if moveMode then
            -- Vertical center guide line for easy alignment
            ctx:rect(math.floor(ctx.width * 0.5), 0, 1, ctx.height, "#4455FF55")
        end
        if moveMode == "drag" and isDragging then
            setCustomXY(mouseX - dragOffsetX, mouseY - dragOffsetY)
        end
        drawHud(ctx, true)
    end,
    onClick = function(screen, x, y, button)
        if moveMode == "drag" then
            if isDragging then
                -- Second click drops the HUD if mouse release wasn't caught
                isDragging = false
                return true
            end
            local layout = computeHudRect(lastScreenW, lastScreenH)
            if x >= layout.drawX and x <= (layout.drawX + layout.scaledW)
                and y >= layout.drawY and y <= (layout.drawY + layout.scaledH) then
                isDragging = true
                dragOffsetX = x - layout.drawX
                dragOffsetY = y - layout.drawY
                return true
            end
            return false
        elseif moveMode == "click" then
            local layout = computeHudRect(lastScreenW, lastScreenH)
            setCustomXY(x - (layout.scaledW * 0.5), y - (layout.scaledH * 0.5))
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

-- Prints /ccb command usage in local client chat
local function printHelp()
    chat.print("§b§l[CCB] §r§7Commands:")
    chat.print("§e  /ccb ui §7- Open visual HUD customizer screen")
    chat.print("§e  /ccb advanced §7- Open Advanced XYZ & Position menu")
    chat.print("§e  /ccb scale <10-100%> §7- Set HUD scale (now: §f" .. getScalePct() .. "%§7)")
    chat.print("§e  /ccb toggle <compass|coordinate|biome|x|y|z|hud> §7- Toggle parts")
    chat.print("§e  /ccb xyz <inline|stacked> §7- Set XYZ layout (now: §f" .. getXyzLayout() .. "§7)")
    chat.print("§e  /ccb pos <CT|LT|RT> §7- Snap to preset (now: §f" .. getPos() .. "§7)")
    chat.print("§e  /ccb xy <x> <y> §7- Set exact custom screen X/Y pixels")
    chat.print("§e  /ccb reset §7- Reset HUD to defaults")
end

-- Client-side /ccb command handler
commands.register("ccb", function(args)
    local sub = args[1] and args[1]:lower() or ""

    if sub == "" or sub == "help" then
        printHelp()
        return
    end

    if sub == "ui" or sub == "menu" or sub == "edit" or sub == "gui" then
        moveMode = nil
        isDragging = false
        ui.open(editorScreen)
        return
    end

    if sub == "advanced" or sub == "adv" then
        moveMode = nil
        isDragging = false
        ui.open(advancedScreen)
        return
    end

    if sub == "scale" then
        local rawVal = args[2]
        if not rawVal then
            chat.print("§c[CCB] Usage: /ccb scale <10-100%>")
            return
        end
        local num = tonumber((rawVal:gsub("%%", "")))
        if not num or num < 10 or num > 100 then
            chat.print("§c[CCB] Scale must be between 10 and 100 (e.g. /ccb scale 80%).")
            return
        end
        storage.scalePct = math.floor(num + 0.5)
        chat.print("§a[CCB] HUD scale set to §f" .. storage.scalePct .. "%")
        return
    end

    if sub == "toggle" then
        local target = args[2] and args[2]:lower() or ""
        if target == "compass" then
            storage.showCompass = not getShowCompass()
            chat.print("§a[CCB] Compass: " .. (storage.showCompass and "§aON" or "§cOFF"))
        elseif target == "biome" then
            storage.showBiome = not getShowBiome()
            chat.print("§a[CCB] Biome: " .. (storage.showBiome and "§aON" or "§cOFF"))
        elseif target == "coordinate" or target == "coordinates" or target == "coords" or target == "coord" then
            storage.showCoords = not getShowCoords()
            chat.print("§a[CCB] Coordinates: " .. (storage.showCoords and "§aON" or "§cOFF"))
        elseif target == "x" then
            storage.showX = not getShowX()
            chat.print("§a[CCB] X Coordinate: " .. (storage.showX and "§aON" or "§cOFF"))
        elseif target == "y" then
            storage.showY = not getShowY()
            chat.print("§a[CCB] Y Coordinate: " .. (storage.showY and "§aON" or "§cOFF"))
        elseif target == "z" then
            storage.showZ = not getShowZ()
            chat.print("§a[CCB] Z Coordinate: " .. (storage.showZ and "§aON" or "§cOFF"))
        elseif target == "hud" or target == "all" then
            storage.enabled = not getEnabled()
            chat.print("§a[CCB] HUD: " .. (storage.enabled and "§aON" or "§cOFF"))
        else
            chat.print("§c[CCB] Usage: /ccb toggle <compass|coordinate|biome|x|y|z|hud>")
        end
        return
    end

    if sub == "xyz" then
        local mode = args[2] and args[2]:lower() or ""
        if mode == "inline" or mode == "stacked" then
            storage.xyzLayout = mode
            chat.print("§a[CCB] XYZ layout set to §f" .. mode)
        else
            chat.print("§c[CCB] Usage: /ccb xyz <inline|stacked>")
        end
        return
    end

    if sub == "pos" or sub == "position" then
        local p = args[2] and args[2]:upper() or ""
        if p == "CENTER-TOP" or p == "CENTER" then p = "CT" end
        if p == "LEFT-TOP" or p == "LEFT" then p = "LT" end
        if p == "RIGHT-TOP" or p == "RIGHT" then p = "RT" end

        if p == "CT" or p == "LT" or p == "RT" then
            storage.pos = p
            local label = (p == "CT" and "Center-Top") or (p == "LT" and "Left-Top") or "Right-Top"
            chat.print("§a[CCB] Position set to §f" .. p .. " (" .. label .. ")")
        else
            chat.print("§c[CCB] Usage: /ccb pos <CT|LT|RT>")
        end
        return
    end

    if sub == "xy" then
        local nx = tonumber(args[2])
        local ny = tonumber(args[3])
        if not nx or not ny then
            chat.print("§c[CCB] Usage: /ccb xy <x> <y>")
            return
        end
        setCustomXY(nx, ny)
        chat.print(string.format("§a[CCB] Custom HUD position set to §f%d, %d", storage.customX, storage.customY))
        return
    end

    if sub == "reset" then
        resetAllDefaults()
        chat.print("§a[CCB] HUD settings reset to defaults.")
        return
    end

    chat.print("§c[CCB] Unknown subcommand '" .. sub .. "'. Type §e/ccb help§c.")
end, "Customize Coordinate, Compass & Biome HUD")

-- Register HUD render hook
hud.add("center_top_coords_biome", function(ctx)
    drawHud(ctx, false)
end)

-- HUD Manager attachment (works standalone if hud_manager is not installed)
local managerEntry = {
    id = "ccb_hud",
    name = "CCB",
    version = "1.5.1",
    description = "Fixed-width center-top coordinates, biome detector & scrolling compass.",
    isEnabled = getEnabled,
    setEnabled = function(val)
        storage.enabled = (val == true)
    end,
    openSettings = function()
        moveMode = nil
        isDragging = false
        openedFromManager = true
        ui.open(editorScreen)
    end,
    openAdvanced = function()
        moveMode = nil
        isDragging = false
        openedFromManager = true
        ui.open(advancedScreen)
    end,
    reset = resetAllDefaults,
}

-- Export descriptor for auto-discovery regardless of mod load order
mod.export = { hudManager = managerEntry }

-- Actively attach if hud_manager is already loaded
if mods and type(mods.get) == "function" then
    local ok, mgr = pcall(mods.get, "hud_manager")
    if ok and type(mgr) == "table" and type(mgr.register) == "function" then
        pcall(mgr.register, managerEntry)
    end
end
