-- name: Target & Player Healthbar HUD
-- id: healthbar_hud
-- version: 1.1.5
-- description: Clean mob/player target healthbar and optional self healthbar with damage trail, HUD/Float damage popups, Drag & Drop + Click-to-Move, Advanced menu, /hb commands, and HUD Manager integration.

-- Mod menu fallback toggles (overridden by persistent `storage` once changed via /hb or UI)
settings.toggle("enabled", { label = "Show Healthbar HUD", default = true })
settings.toggle("showTarget", { label = "Show Target Health", default = true })
settings.toggle("showSelf", { label = "Show Self Health", default = false })
settings.toggle("showDistance", { label = "Show Target Distance", default = true })
settings.toggle("showTag", { label = "Show Mob/Player Tag", default = true })

-- Runtime state (reused across frames for zero-GC-churn rendering)
local lastTargetName = nil
local lastTargetIsPlayer = false
local lastTargetHp = 0
local lastTargetMaxHp = 20
local lastTargetDist = 0
local lastTargetUuid = nil
local holdFrames = 0

-- Smooth animated bar values (0.0..1.0)
local smoothTargetPct = 1.0
local trailTargetPct = 1.0
local smoothSelfPct = 1.0

-- Damage-taken indicator state ("hud" badge vs "float" circle popups)
local hudDmgText = ""
local hudDmgColor = "FF5555"
local hudDmgUntil = 0
local prevPlayerY = nil
local isPlayerFalling = false
local lastFallTime = -10

local function nowSec()
    if os and type(os.clock) == "function" then
        return os.clock()
    end
    return 0
end
local floatDmgPool = {}
local HEX_BYTE = {}
for i = 0, 255 do
    HEX_BYTE[i] = string.format("%02X", i)
end

-- Editor interaction state: moveMode = nil | "drag" | "click"
local moveMode = nil
local isDragging = false
local dragOffsetX = 0
local dragOffsetY = 0
local lastScreenW = 480
local lastScreenH = 270
local openedFromManager = false

-- Reusable layout table (avoids per-frame table allocations)
local hudLayout = {
    boxW = 160,
    boxH = 28,
    scale = 1,
    scaledW = 160,
    scaledH = 28,
    drawX = 0,
    drawY = 46,
    showTargetCard = false,
    showSelfCard = false,
}

-- Persistent setting getters
local function getEnabled()
    if storage.enabled ~= nil then return storage.enabled end
    return settings.enabled
end

local function getShowTarget()
    if storage.showTarget ~= nil then return storage.showTarget end
    return settings.showTarget
end

local function getShowSelf()
    if storage.showSelf ~= nil then return storage.showSelf end
    return settings.showSelf
end

local function getShowDistance()
    if storage.showDistance ~= nil then return storage.showDistance end
    return settings.showDistance
end

local function getShowTag()
    if storage.showTag ~= nil then return storage.showTag end
    return settings.showTag
end

local function getScalePct()
    local s = tonumber(storage.scalePct) or 100
    if s < 10 then s = 10 elseif s > 100 then s = 100 end
    return s
end

local function getPos()
    local p = storage.pos or "CT"
    if p ~= "CT" and p ~= "LT" and p ~= "RT" and p ~= "CB" and p ~= "CUSTOM" then return "CT" end
    return p
end

local function getDamageMode()
    local m = storage.damageMode or "hud"
    if m ~= "hud" and m ~= "float" and m ~= "off" then return "hud" end
    return m
end

local function getFloatBg()
    if storage.floatBg ~= nil then return storage.floatBg end
    return true
end

local function getFloatTextOpacity()
    local v = tonumber(storage.floatTextOpacity) or 100
    if v < 10 then v = 10 elseif v > 100 then v = 100 end
    return v
end

local function getFloatBgOpacity()
    local v = tonumber(storage.floatBgOpacity) or 75
    if v < 10 then v = 10 elseif v > 100 then v = 100 end
    return v
end

local function getShowHitEffects()
    if storage.showHitEffects ~= nil then return storage.showHitEffects end
    return true
end

local function getDmgDuration()
    local v = tonumber(storage.dmgDuration) or 1.5
    if v < 0.5 then v = 0.5 elseif v > 5.0 then v = 5.0 end
    return v
end

-- Formats HP cleanly (integer if whole number, 1 decimal otherwise)
local function formatHp(val)
    local rounded = math.floor(val * 10 + 0.5) / 10
    if rounded == math.floor(rounded) then
        return tostring(math.floor(rounded))
    end
    return string.format("%.1f", rounded)
end

-- Classifies a hit into Crit / Strong / Normal / Weak and returns (formattedText, hexRgb6)
local function classifyHit(dmg)
    local base = "-" .. formatHp(dmg)
    if not getShowHitEffects() then
        return base, "FF5555"
    end

    -- Detect airborne descending state with 0.35s grace window so landing before HP sync still counts
    local isCrit = isPlayerFalling or ((nowSec() - lastFallTime) <= 0.35)
    if not isCrit and player.exists() and type(player.onGround) == "function" then
        local okG, onGround = pcall(player.onGround)
        if okG and onGround == false then
            if type(player.vel) == "function" then
                local okV, _, vy, _ = pcall(player.vel)
                if okV and vy and vy < -0.01 then
                    isCrit = true
                end
            else
                isCrit = true
            end
        end
    end

    if isCrit then
        return base .. " ⏬", "FF5555"
    elseif dmg >= 7.0 then
        return base .. " ▲", "FF5555"
    elseif dmg >= 2.5 then
        return base, "FF5555"
    else
        return base .. " ▼", "FF5555"
    end
end

-- Picks healthbar color based on HP percentage (green -> yellow -> orange -> red)
local function healthColor(pct)
    if pct > 0.6 then return "#55FF55" end
    if pct > 0.35 then return "#FFFF55" end
    if pct > 0.18 then return "#FFAA00" end
    return "#FF5555"
end

-- Computes HUD bounding box and screen position into reusable hudLayout
local function computeHudRect(screenW, screenH, isPreview)
    local wantTarget = getShowTarget() and (isPreview or holdFrames > 0)
    local wantSelf = getShowSelf()

    local boxW = 160
    local targetH = wantTarget and 28 or 0
    local selfH = wantSelf and 22 or 0
    local gap = (wantTarget and wantSelf) and 4 or 0
    local boxH = targetH + gap + selfH
    if boxH == 0 and isPreview then
        wantTarget = true
        boxH = 28
    end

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
    elseif pos == "CB" then
        drawX = (screenW - scaledW) * 0.5
        drawY = screenH - scaledH - 48 -- Clears hotbar & hearts
    else
        drawX = (screenW - scaledW) * 0.5
        drawY = 46 -- Sits cleanly below center-top CCB HUD if both are enabled
    end

    hudLayout.boxW = boxW
    hudLayout.boxH = boxH
    hudLayout.scale = scale
    hudLayout.scaledW = scaledW
    hudLayout.scaledH = scaledH
    hudLayout.drawX = math.floor(drawX + 0.5)
    hudLayout.drawY = math.floor(drawY + 0.5)
    hudLayout.showTargetCard = wantTarget
    hudLayout.showSelfCard = wantSelf
    return hudLayout
end

-- Draws a single healthbar card at local Y offset
local function drawHealthCard(ctx, y, w, h, title, rightText, hp, maxHp, fillPct, trailPct, accentColor)
    -- Dark translucent card + top accent line
    ctx:rect(0, y, w, h, "#96000000")
    ctx:rect(0, y, w, 1, accentColor)

    -- Header row: entity name (left) and HP/distance text (right)
    ctx:text(title, 5, y + 4, "#FFFFFF")
    if rightText and rightText ~= "" then
        local rw = ctx:textWidth(rightText)
        ctx:text(rightText, w - rw - 5, y + 4, "#CCCCCC")
    end

    -- Health bar track
    local barX = 5
    local barY = y + h - 10
    local barW = w - 10
    local barH = 6
    ctx:rect(barX, barY, barW, barH, "#AA1A1A1A")

    -- White damage-trail bar (smoothly shrinks behind actual HP)
    if trailPct > fillPct then
        local trailW = math.floor(barW * math.max(0, math.min(1, trailPct)) + 0.5)
        if trailW > 0 then
            ctx:rect(barX, barY, trailW, barH, "#CCFFFFFF")
        end
    end

    -- Actual HP fill bar
    local fillW = math.floor(barW * math.max(0, math.min(1, fillPct)) + 0.5)
    if fillW > 0 then
        ctx:rect(barX, barY, fillW, barH, healthColor(fillPct))
    end
end

-- Updates target entity state from player.lookingAt()
local function updateTargetState()
    if not player.exists() then
        holdFrames = 0
        return
    end

    local target = player.lookingAt()
    if target and target.type == "entity" and target.health ~= nil and target.maxHealth ~= nil and target.maxHealth > 0 then
        local switched = (target.uuid ~= lastTargetUuid)
        local newHp = math.max(0, target.health)

        -- Detect damage taken on the same target
        if not switched and newHp < lastTargetHp then
            local dmg = lastTargetHp - newHp
            if dmg >= 0.05 then
                local mode = getDamageMode()
                local dmgStr, dmgColor = classifyHit(dmg)
                local dur = getDmgDuration()
                if mode == "hud" then
                    hudDmgText = dmgStr
                    hudDmgColor = dmgColor
                    hudDmgUntil = nowSec() + dur
                elseif mode == "float" then
                    local angle = math.random() * 6.283185
                    local radius = 18 + math.random() * 14
                    floatDmgPool[#floatDmgPool + 1] = {
                        text = dmgStr,
                        color = dmgColor,
                        x = math.cos(angle) * radius,
                        y = math.sin(angle) * radius,
                        vx = math.cos(angle) * 0.25,
                        vy = math.sin(angle) * 0.25 - 0.15,
                        born = nowSec(),
                        dur = dur,
                    }
                    if #floatDmgPool > 16 then
                        table.remove(floatDmgPool, 1)
                    end
                end
            end
        end

        lastTargetUuid = target.uuid
        lastTargetName = target.name or "Unknown"
        lastTargetIsPlayer = target.isPlayer == true
        lastTargetHp = newHp
        lastTargetMaxHp = math.max(1, target.maxHealth)
        lastTargetDist = target.distance or 0
        holdFrames = 120 -- Keep visible ~2s after looking away

        local pct = math.max(0, math.min(1, lastTargetHp / lastTargetMaxHp))
        if switched then
            smoothTargetPct = pct
            trailTargetPct = pct
            hudDmgUntil = 0
        end
    elseif holdFrames > 0 then
        holdFrames = holdFrames - 1
        -- Still track lastTargetUuid in nearby entities so fast flicks/movement don't miss damage ticks
        if lastTargetUuid and world and type(world.entities) == "function" then
            local ok, list = pcall(world.entities, 24)
            if ok and type(list) == "table" then
                for i = 1, #list do
                    local e = list[i]
                    if e and e.uuid == lastTargetUuid and e.health ~= nil then
                        local newHp = math.max(0, e.health)
                        if newHp < lastTargetHp then
                            local dmg = lastTargetHp - newHp
                            if dmg >= 0.05 then
                                local mode = getDamageMode()
                                local dmgStr, dmgColor = classifyHit(dmg)
                                local dur = getDmgDuration()
                                if mode == "hud" then
                                    hudDmgText = dmgStr
                                    hudDmgColor = dmgColor
                                    hudDmgUntil = nowSec() + dur
                                elseif mode == "float" then
                                    local angle = math.random() * 6.283185
                                    local radius = 18 + math.random() * 14
                                    floatDmgPool[#floatDmgPool + 1] = {
                                        text = dmgStr,
                                        color = dmgColor,
                                        x = math.cos(angle) * radius,
                                        y = math.sin(angle) * radius,
                                        vx = math.cos(angle) * 0.25,
                                        vy = math.sin(angle) * 0.25 - 0.15,
                                        born = nowSec(),
                                        dur = dur,
                                    }
                                    if #floatDmgPool > 16 then
                                        table.remove(floatDmgPool, 1)
                                    end
                                end
                            end
                        end
                        lastTargetHp = newHp
                        if e.distance ~= nil then lastTargetDist = e.distance end
                        break
                    end
                end
            end
        end
    end

    -- Smoothly animate HP fill and damage trail
    if holdFrames > 0 then
        local targetPct = math.max(0, math.min(1, lastTargetHp / lastTargetMaxHp))
        smoothTargetPct = smoothTargetPct + (targetPct - smoothTargetPct) * 0.25
        if trailTargetPct > targetPct then
            trailTargetPct = math.max(targetPct, trailTargetPct - 0.015)
        else
            trailTargetPct = targetPct
        end
    end
end

-- Main HUD renderer (used both in-game and as live preview inside editor screens)
local function drawHud(ctx, isPreview)
    if player.exists() then
        local _, py, _ = player.pos()
        if prevPlayerY ~= nil then
            isPlayerFalling = (py < prevPlayerY - 0.002)
            if isPlayerFalling then
                lastFallTime = nowSec()
            end
        end
        prevPlayerY = py
    else
        prevPlayerY = nil
        isPlayerFalling = false
    end

    if not isPreview and not getEnabled() then return end
    if not isPreview and not player.exists() then return end

    lastScreenW = ctx.width
    lastScreenH = ctx.height

    if not isPreview then
        updateTargetState()
    end

    local layout = computeHudRect(ctx.width, ctx.height, isPreview)
    if not layout.showTargetCard and not layout.showSelfCard then return end

    ctx:push()
    ctx:translate(layout.drawX, layout.drawY)
    ctx:scale(layout.scale)

    local curY = 0

    -- Target mob / player healthbar card
    if layout.showTargetCard then
        local name = (not isPreview and lastTargetName) or "Zombie"
        local isP = (not isPreview and lastTargetIsPlayer) or false
        local hp = (not isPreview and lastTargetHp) or 14
        local maxHp = (not isPreview and lastTargetMaxHp) or 20
        local dist = (not isPreview and lastTargetDist) or 4.2
        local fillPct = isPreview and 0.70 or smoothTargetPct
        local trailPct = isPreview and 0.85 or trailTargetPct

        local title = name
        if getShowTag() then
            title = (isP and "[P] " or "[M] ") .. title
        end
        local rightText = formatHp(hp) .. "/" .. formatHp(maxHp)
        if getShowDistance() then
            rightText = rightText .. string.format(" (%.1fm)", dist)
        end

        local accent = isP and "#55AAFF" or "#FF6666"
        drawHealthCard(ctx, curY, layout.boxW, 28, title, rightText, hp, maxHp, fillPct, trailPct, accent)

        -- In "hud" mode, show damage taken badge on the right side of the card
        if getDamageMode() == "hud" and (isPreview or nowSec() < hudDmgUntil) then
            local dmgLabel = isPreview and (getShowHitEffects() and "-7.5 ⏬" or "-4.5") or hudDmgText
            local dtw = ctx:textWidth(dmgLabel)
            ctx:rect(layout.boxW + 3, curY + 8, dtw + 6, 12, "#B0000000")
            ctx:text(dmgLabel, layout.boxW + 6, curY + 10, "#FF5555")
        end
        curY = curY + 32
    end

    -- Self player healthbar card
    if layout.showSelfCard then
        local hp = (player.exists() and player.health()) or 20
        local maxHp = (player.exists() and player.maxHealth()) or 20
        local pct = math.max(0, math.min(1, hp / math.max(1, maxHp)))
        smoothSelfPct = smoothSelfPct + (pct - smoothSelfPct) * 0.25
        local rightText = formatHp(hp) .. "/" .. formatHp(maxHp) .. " HP"
        drawHealthCard(ctx, curY, layout.boxW, 22, "You", rightText, hp, maxHp, smoothSelfPct, smoothSelfPct, "#55FF55")
    end

    -- Outline HUD box when previewing inside editor screens
    if isPreview then
        local bCol = isDragging and "#FF55FF55" or (moveMode and "#FFFFFF55" or "#CC55AAFF")
        ctx:rect(0, 0, layout.boxW, 1, bCol)
        ctx:rect(0, layout.boxH - 1, layout.boxW, 1, bCol)
        ctx:rect(0, 0, 1, layout.boxH, bCol)
        ctx:rect(layout.boxW - 1, 0, 1, layout.boxH, bCol)
    end

    ctx:pop()

    -- In "float" mode, render floating damage numbers in a circle around the crosshair
    if not isPreview and getDamageMode() == "float" and #floatDmgPool > 0 then
        local cx = ctx.width * 0.5
        local cy = ctx.height * 0.5
        local useBg = getFloatBg()
        local textMaxAlpha = getFloatTextOpacity() * 0.01
        local bgMaxAlpha = getFloatBgOpacity() * 0.01

        local curTime = nowSec()
        for i = #floatDmgPool, 1, -1 do
            local p = floatDmgPool[i]
            local elapsed = curTime - p.born
            if elapsed >= p.dur then
                table.remove(floatDmgPool, i)
            else
                p.x = p.x + p.vx
                p.y = p.y + p.vy
                -- Stay at full configured opacity for the first 60% of duration, then fade out
                local lifeRatio = 1 - (elapsed / p.dur)
                local fade = (lifeRatio > 0.4) and 1.0 or (lifeRatio / 0.4)

                local tw = ctx:textWidth(p.text)
                local tx = math.floor(cx + p.x - tw * 0.5)
                local ty = math.floor(cy + p.y)

                if useBg then
                    local bgA = math.max(0, math.min(255, math.floor(fade * bgMaxAlpha * 255 + 0.5)))
                    ctx:rect(tx - 3, ty - 2, tw + 6, 12, "#" .. HEX_BYTE[bgA] .. "000000")
                end

                local txtA = math.max(0, math.min(255, math.floor(fade * textMaxAlpha * 255 + 0.5)))
                ctx:text(p.text, tx, ty, "#" .. HEX_BYTE[txtA] .. (p.color or "FF5555"))
            end
        end
    end
end

-- Clamps custom X/Y inside the current screen bounds
local function setCustomXY(nx, ny)
    local layout = computeHudRect(lastScreenW, lastScreenH, true)
    storage.pos = "CUSTOM"
    storage.customX = math.max(0, math.min(math.floor(lastScreenW - layout.scaledW), math.floor(nx + 0.5)))
    storage.customY = math.max(0, math.min(math.floor(lastScreenH - layout.scaledH), math.floor(ny + 0.5)))
end

-- Resets all persistent preferences back to defaults
local function resetAllDefaults()
    storage.enabled = true
    storage.showTarget = true
    storage.showSelf = false
    storage.showDistance = true
    storage.showTag = true
    storage.scalePct = 100
    storage.pos = "CT"
    storage.customX = nil
    storage.customY = nil
end

-- Stop dragging when mouse button is released
on("mouse_click", function(e)
    if isDragging and e and e.action == "release" then
        isDragging = false
    end
end)

local editorScreen
local advancedScreen

-- Advanced Position & Options Menu (/hb advanced)
advancedScreen = ui.screen({
    title = "Healthbar Advanced Settings",
    init = function(s)
        local layout = computeHudRect(lastScreenW, lastScreenH, true)
        local maxX = math.max(0, math.floor(lastScreenW - layout.scaledW))
        local maxY = math.max(0, math.floor(lastScreenH - layout.scaledH))
        local curX = layout.drawX
        local curY = layout.drawY

        s:label({
            text = string.format("Pos: %s (%d, %d)  |  Scale: %d%%", getPos(), curX, curY, getScalePct()),
            centered = true
        })

        s:slider({
            label = "HUD Scale (%)",
            min = 10,
            max = 100,
            default = getScalePct(),
            onChange = function(val)
                storage.scalePct = math.floor(val + 0.5)
            end
        })

        local sw = s.width or 420
        local colW = 148
        local gap = 8
        local leftX = math.floor(sw * 0.5 - colW - gap * 0.5)
        local rightX = math.floor(sw * 0.5 + gap * 0.5)
        local rowY = 44

        s:slider({
            x = leftX, y = rowY, width = colW, height = 20,
            label = "Screen X",
            min = 0,
            max = math.max(1, maxX),
            default = math.min(curX, math.max(1, maxX)),
            onChange = function(val)
                local cur = computeHudRect(lastScreenW, lastScreenH, true)
                setCustomXY(val, storage.customY or cur.drawY)
            end
        })

        s:slider({
            x = rightX, y = rowY, width = colW, height = 20,
            label = "Screen Y",
            min = 0,
            max = math.max(1, maxY),
            default = math.min(curY, math.max(1, maxY)),
            onChange = function(val)
                local cur = computeHudRect(lastScreenW, lastScreenH, true)
                setCustomXY(storage.customX or cur.drawX, val)
            end
        })
        rowY = rowY + 24

        local qW = 72
        s:button({
            x = leftX, y = rowY, width = qW, height = 20,
            text = "X -1px",
            onClick = function() setCustomXY(curX - 1, curY); s:rebuild() end
        })
        s:button({
            x = leftX + qW + 4, y = rowY, width = qW, height = 20,
            text = "X +1px",
            onClick = function() setCustomXY(curX + 1, curY); s:rebuild() end
        })
        s:button({
            x = rightX, y = rowY, width = qW, height = 20,
            text = "Y -1px",
            onClick = function() setCustomXY(curX, curY - 1); s:rebuild() end
        })
        s:button({
            x = rightX + qW + 4, y = rowY, width = qW, height = 20,
            text = "Y +1px",
            onClick = function() setCustomXY(curX, curY + 1); s:rebuild() end
        })
        rowY = rowY + 24

        s:button({
            x = leftX, y = rowY, width = colW, height = 20,
            text = "Distance: " .. (getShowDistance() and "ON" or "OFF"),
            onClick = function() storage.showDistance = not getShowDistance(); s:rebuild() end
        })
        s:button({
            x = rightX, y = rowY, width = colW, height = 20,
            text = "[M]/[P] Tag: " .. (getShowTag() and "ON" or "OFF"),
            onClick = function() storage.showTag = not getShowTag(); s:rebuild() end
        })
        rowY = rowY + 24

        s:button({
            x = leftX, y = rowY, width = colW, height = 20,
            text = "Damage: " .. getDamageMode():upper(),
            onClick = function()
                local m = getDamageMode()
                storage.damageMode = (m == "hud" and "float") or (m == "float" and "off") or "hud"
                s:rebuild()
            end
        })
        s:button({
            x = rightX, y = rowY, width = colW, height = 20,
            text = "Hit Tier: " .. (getShowHitEffects() and "ON" or "OFF"),
            onClick = function() storage.showHitEffects = not getShowHitEffects(); s:rebuild() end
        })
        rowY = rowY + 24

        s:button({
            x = leftX, y = rowY, width = colW, height = 20,
            text = "Float BG: " .. (getFloatBg() and "ON" or "OFF"),
            onClick = function() storage.floatBg = not getFloatBg(); s:rebuild() end
        })
        s:slider({
            x = rightX, y = rowY, width = colW, height = 20,
            label = "Text Opacity (%)",
            min = 10,
            max = 100,
            default = getFloatTextOpacity(),
            onChange = function(val)
                storage.floatTextOpacity = math.floor(val + 0.5)
            end
        })
        rowY = rowY + 24

        s:slider({
            x = leftX, y = rowY, width = colW, height = 20,
            label = "BG Opacity (%)",
            min = 10,
            max = 100,
            default = getFloatBgOpacity(),
            onChange = function(val)
                storage.floatBgOpacity = math.floor(val + 0.5)
            end
        })
        s:slider({
            x = rightX, y = rowY, width = colW, height = 20,
            label = "Dmg Time (0.1s)",
            min = 5,
            max = 50,
            default = math.floor(getDmgDuration() * 10 + 0.5),
            onChange = function(val)
                storage.dmgDuration = math.floor(val + 0.5) / 10
            end
        })
        rowY = rowY + 24

        s:button({
            x = leftX, y = rowY, width = colW * 2 + gap, height = 20,
            text = "< Back to Customizer",
            onClick = function() ui.open(editorScreen) end
        })
    end,
    render = function(screen, ctx, mouseX, mouseY, delta)
        drawHud(ctx, true)
    end,
})

-- Main Visual Customizer Screen (/hb ui)
editorScreen = ui.screen({
    title = "Healthbar HUD Customizer",
    init = function(s)
        local posLabel = getPos()
        if posLabel == "CUSTOM" then
            posLabel = string.format("CUSTOM (%d, %d)", storage.customX or 0, storage.customY or 0)
        end

        s:label({
            text = "Pos: " .. posLabel .. "  |  Scale: " .. getScalePct() .. "%",
            centered = true
        })

        if moveMode == "drag" then
            s:label({ text = "DRAG & DROP: Grab the Healthbar box and drag it anywhere!", centered = true })
            s:button({
                text = "Done Moving",
                onClick = function() moveMode = nil; isDragging = false; s:rebuild() end
            })
            return
        elseif moveMode == "click" then
            s:label({ text = "CLICK TO MOVE: Click anywhere on screen to place Healthbar!", centered = true })
            s:button({
                text = "Done Moving",
                onClick = function() moveMode = nil; isDragging = false; s:rebuild() end
            })
            return
        end

        s:button({
            text = "Drag & Drop Healthbar",
            onClick = function() moveMode = "drag"; isDragging = false; s:rebuild() end
        })
        s:button({
            text = "Click to Move Healthbar",
            onClick = function() moveMode = "click"; isDragging = false; s:rebuild() end
        })
        s:button({
            text = "Preset: " .. getPos() .. "  [Cycle CT -> CB -> LT -> RT]",
            onClick = function()
                local p = getPos()
                storage.pos = (p == "CT" and "CB") or (p == "CB" and "LT") or (p == "LT" and "RT") or "CT"
                s:rebuild()
            end
        })
        s:button({
            text = "Target Healthbar (Mobs/Players): " .. (getShowTarget() and "ON" or "OFF"),
            onClick = function() storage.showTarget = not getShowTarget(); s:rebuild() end
        })
        s:button({
            text = "Self Healthbar (You): " .. (getShowSelf() and "ON" or "OFF"),
            onClick = function() storage.showSelf = not getShowSelf(); s:rebuild() end
        })
        s:button({
            text = "Advanced Position & Options...",
            onClick = function() ui.open(advancedScreen) end
        })
        s:button({
            text = "Reset Defaults",
            onClick = function() resetAllDefaults(); s:rebuild() end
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
                isDragging = false
                return true
            end
            local layout = computeHudRect(lastScreenW, lastScreenH, true)
            if x >= layout.drawX and x <= (layout.drawX + layout.scaledW)
                and y >= layout.drawY and y <= (layout.drawY + layout.scaledH) then
                isDragging = true
                dragOffsetX = x - layout.drawX
                dragOffsetY = y - layout.drawY
                return true
            end
            return false
        elseif moveMode == "click" then
            local layout = computeHudRect(lastScreenW, lastScreenH, true)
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

-- /hb custom command
local function printHelp()
    chat.print("§c§l[Healthbar] §r§7Commands:")
    chat.print("§e  /hb ui §7- Open visual Healthbar customizer")
    chat.print("§e  /hb advanced §7- Open Advanced Position & Options menu")
    chat.print("§e  /hb scale <10-100%> §7- Set HUD scale (now: §f" .. getScalePct() .. "%§7)")
    chat.print("§e  /hb toggle <target|self|distance|tag|hud> §7- Toggle parts")
    chat.print("§e  /hb dmg <hud|float|off> §7- Damage taken display (now: §f" .. getDamageMode() .. "§7)")
    chat.print("§e  /hb effects §7- Toggle Crit/Strong/Normal/Weak effects (now: §f" .. (getShowHitEffects() and "ON" or "OFF") .. "§7)")
    chat.print("§e  /hb floatbg <on|off|10-100%> §7- Float background toggle/opacity")
    chat.print("§e  /hb floattext <10-100%> §7- Float text opacity (now: §f" .. getFloatTextOpacity() .. "%§7)")
    chat.print("§e  /hb pos <CT|CB|LT|RT> §7- Snap to preset (now: §f" .. getPos() .. "§7)")
    chat.print("§e  /hb xy <x> <y> §7- Set exact custom screen X/Y pixels")
    chat.print("§e  /hb reset §7- Reset Healthbar to defaults")
end

commands.register("hb", function(args)
    local sub = args[1] and args[1]:lower() or ""

    if sub == "" or sub == "help" then
        printHelp()
        return
    end

    if sub == "ui" or sub == "menu" or sub == "edit" then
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
        local num = rawVal and tonumber((rawVal:gsub("%%", "")))
        if not num or num < 10 or num > 100 then
            chat.print("§c[Healthbar] Usage: /hb scale <10-100%>")
            return
        end
        storage.scalePct = math.floor(num + 0.5)
        chat.print("§a[Healthbar] Scale set to §f" .. storage.scalePct .. "%")
        return
    end

    if sub == "toggle" then
        local target = args[2] and args[2]:lower() or ""
        if target == "target" or target == "mob" then
            storage.showTarget = not getShowTarget()
            chat.print("§a[Healthbar] Target: " .. (storage.showTarget and "§aON" or "§cOFF"))
        elseif target == "self" or target == "player" or target == "me" then
            storage.showSelf = not getShowSelf()
            chat.print("§a[Healthbar] Self: " .. (storage.showSelf and "§aON" or "§cOFF"))
        elseif target == "distance" or target == "dist" then
            storage.showDistance = not getShowDistance()
            chat.print("§a[Healthbar] Distance: " .. (storage.showDistance and "§aON" or "§cOFF"))
        elseif target == "tag" then
            storage.showTag = not getShowTag()
            chat.print("§a[Healthbar] Tag: " .. (storage.showTag and "§aON" or "§cOFF"))
        elseif target == "hud" or target == "all" then
            storage.enabled = not getEnabled()
            chat.print("§a[Healthbar] HUD: " .. (storage.enabled and "§aON" or "§cOFF"))
        else
            chat.print("§c[Healthbar] Usage: /hb toggle <target|self|distance|tag|hud>")
        end
        return
    end

    if sub == "dmg" or sub == "damage" then
        local m = args[2] and args[2]:lower() or ""
        if m == "hud" or m == "float" or m == "off" then
            storage.damageMode = m
            chat.print("§a[Healthbar] Damage display set to §f" .. m:upper())
        else
            chat.print("§c[Healthbar] Usage: /hb dmg <hud|float|off>")
        end
        return
    end

    if sub == "effects" or sub == "effect" or sub == "crit" then
        storage.showHitEffects = not getShowHitEffects()
        chat.print("§a[Healthbar] Hit Effects (Crit/Tier): " .. (storage.showHitEffects and "§aON" or "§cOFF"))
        return
    end

    if sub == "floatbg" then
        local arg = args[2] and args[2]:lower() or ""
        if arg == "" or arg == "toggle" then
            storage.floatBg = not getFloatBg()
            chat.print("§a[Healthbar] Float background: " .. (storage.floatBg and "§aON" or "§cOFF"))
        elseif arg == "on" then
            storage.floatBg = true
            chat.print("§a[Healthbar] Float background: §aON")
        elseif arg == "off" then
            storage.floatBg = false
            chat.print("§a[Healthbar] Float background: §cOFF")
        else
            local num = tonumber((arg:gsub("%%", "")))
            if not num or num < 10 or num > 100 then
                chat.print("§c[Healthbar] Usage: /hb floatbg <on|off|10-100%>")
                return
            end
            storage.floatBg = true
            storage.floatBgOpacity = math.floor(num + 0.5)
            chat.print("§a[Healthbar] Float BG opacity set to §f" .. storage.floatBgOpacity .. "%")
        end
        return
    end

    if sub == "floattext" then
        local rawVal = args[2]
        local num = rawVal and tonumber((rawVal:gsub("%%", "")))
        if not num or num < 10 or num > 100 then
            chat.print("§c[Healthbar] Usage: /hb floattext <10-100%>")
            return
        end
        storage.floatTextOpacity = math.floor(num + 0.5)
        chat.print("§a[Healthbar] Float text opacity set to §f" .. storage.floatTextOpacity .. "%")
        return
    end

    if sub == "pos" or sub == "position" then
        local p = args[2] and args[2]:upper() or ""
        if p == "CT" or p == "CB" or p == "LT" or p == "RT" then
            storage.pos = p
            chat.print("§a[Healthbar] Position set to §f" .. p)
        else
            chat.print("§c[Healthbar] Usage: /hb pos <CT|CB|LT|RT>")
        end
        return
    end

    if sub == "xy" then
        local nx = tonumber(args[2])
        local ny = tonumber(args[3])
        if not nx or not ny then
            chat.print("§c[Healthbar] Usage: /hb xy <x> <y>")
            return
        end
        setCustomXY(nx, ny)
        chat.print(string.format("§a[Healthbar] Position set to §f%d, %d", storage.customX, storage.customY))
        return
    end

    if sub == "reset" then
        resetAllDefaults()
        chat.print("§a[Healthbar] Settings reset to defaults.")
        return
    end

    chat.print("§c[Healthbar] Unknown subcommand '" .. sub .. "'. Type §e/hb help§c.")
end, "Customize Target & Player Healthbar HUD")

-- Register HUD render hook
hud.add("target_player_healthbar", function(ctx)
    drawHud(ctx, false)
end)

-- HUD Manager attachment (works standalone if hud_manager is not installed)
local managerEntry = {
    id = "healthbar_hud",
    name = "HealthBar",
    version = "1.1.5",
    description = "Mob/player healthbar with damage trail and HUD/Float damage numbers.",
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
