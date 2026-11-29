-- name: Mod Menu
-- id: hud_manager
-- version: 1.1.1
-- description: Central menu for compatible Lua HUD mods. Pause menu button under Save and Quit, keybind (M), Import button, and a public API for mods.

-- Registry of mods that actively called hud_manager.register(entry)
local registeredMods = {}

-- Validates and normalizes a mod descriptor table
local function normalizeEntry(entry, fallbackId, fallbackName, fallbackVersion)
    if type(entry) ~= "table" then return nil end
    local id = entry.id or fallbackId
    if type(id) ~= "string" or id == "" then return nil end
    return {
        id = id,
        name = entry.name or fallbackName or id,
        version = entry.version or fallbackVersion or "",
        description = entry.description or "",
        isEnabled = (type(entry.isEnabled) == "function") and entry.isEnabled or nil,
        setEnabled = (type(entry.setEnabled) == "function") and entry.setEnabled or nil,
        openSettings = (type(entry.openSettings) == "function") and entry.openSettings or nil,
        openAdvanced = (type(entry.openAdvanced) == "function") and entry.openAdvanced or nil,
        reset = (type(entry.reset) == "function") and entry.reset or nil,
    }
end

-- Collects all compatible mods from both active registration and dynamic mods.list() discovery
local function collectCompatibleMods()
    local byId = {}

    -- 1. Include mods that actively attached via mods.get("hud_manager").register(...)
    for id, entry in pairs(registeredMods) do
        byId[id] = entry
    end

    -- 2. Scan all loaded mods for `mod.export.hudManager` (handles any load order!)
    if mods and type(mods.list) == "function" and type(mods.get) == "function" then
        local ok, list = pcall(mods.list)
        if ok and type(list) == "table" then
            for _, info in ipairs(list) do
                if info and info.id and info.id ~= "hud_manager" then
                    local okGet, exp = pcall(mods.get, info.id)
                    if okGet and type(exp) == "table" and type(exp.hudManager) == "table" then
                        local norm = normalizeEntry(exp.hudManager, info.id, info.name, info.version)
                        if norm then
                            byId[norm.id] = norm
                        end
                    end
                end
            end
        end
    end

    -- Convert to sorted list for stable UI ordering
    local result = {}
    for _, entry in pairs(byId) do
        result[#result + 1] = entry
    end
    table.sort(result, function(a, b)
        return tostring(a.name):lower() < tostring(b.name):lower()
    end)
    return result
end

local managerScreen
local detailScreen
local selectedMod = nil

-- Per-mod detail & quick-action screen
detailScreen = ui.screen({
    title = "Mod Controls",
    init = function(s)
        local m = selectedMod
        if not m then
            ui.open(managerScreen)
            return
        end

        local header = m.name .. (m.version ~= "" and (" v" .. m.version) or "")
        s:label({ text = header, centered = true })
        if m.description ~= "" then
            s:label({ text = m.description, centered = true })
        end

        if m.isEnabled and m.setEnabled then
            local ok, on = pcall(m.isEnabled)
            local stateText = (ok and on) and "ON" or "OFF"
            s:button({
                text = "Enabled: " .. stateText .. "  [Toggle]",
                onClick = function()
                    pcall(m.setEnabled, not (ok and on))
                    s:rebuild()
                end
            })
        end

        if m.openSettings then
            s:button({
                text = "Open Customizer / Settings",
                onClick = function()
                    pcall(m.openSettings)
                end
            })
        end

        if m.openAdvanced then
            s:button({
                text = "Open Advanced Settings",
                onClick = function()
                    pcall(m.openAdvanced)
                end
            })
        end

        if m.reset then
            s:button({
                text = "Reset Mod to Defaults",
                onClick = function()
                    pcall(m.reset)
                    s:rebuild()
                end
            })
        end

        s:button({
            text = "< Back to Mod Menu",
            onClick = function()
                ui.open(managerScreen)
            end
        })
    end,
})

-- Main Mod Menu screen (2-pane layout, no mod icon PNGs)
managerScreen = ui.screen({
    title = "Mod Menu",
    init = function(s)
        local list = collectCompatibleMods()
        if not selectedMod and #list > 0 then
            selectedMod = list[1]
        elseif selectedMod then
            -- Keep selection synced with refreshed list
            local found = nil
            for _, m in ipairs(list) do
                if m.id == selectedMod.id then found = m; break end
            end
            selectedMod = found or list[1]
        end

        local sw = (s.width and s.width > 0) and s.width or 480
        local sh = (s.height and s.height > 0) and s.height or 270
        local pad = 10
        local topY = 30
        local botY = sh - 28
        local leftW = math.floor((sw - pad * 3) * 0.42)
        local rightX = pad * 2 + leftW
        local rightW = sw - rightX - pad

        -- Left pane: mod list buttons
        for idx, m in ipairs(list) do
            local by = topY + 6 + (idx - 1) * 24
            if by + 20 < botY - 6 then
                local badge = ""
                if m.isEnabled then
                    local ok, on = pcall(m.isEnabled)
                    badge = (ok and on) and " [ON]" or " [OFF]"
                end
                local modRef = m
                s:button({
                    text = m.name .. badge,
                    x = pad + 6,
                    y = by,
                    width = leftW - 12,
                    height = 20,
                    onClick = function()
                        selectedMod = modRef
                        s:rebuild()
                    end
                })
            end
        end

        -- Right pane: selected mod controls
        local m = selectedMod
        if m then
            local btnY = topY + 52
            local halfW = math.floor((rightW - 18) * 0.5)

            if m.isEnabled and m.setEnabled then
                local ok, on = pcall(m.isEnabled)
                local stateText = (ok and on) and "ON" or "OFF"
                s:button({
                    text = "Enabled: " .. stateText,
                    x = rightX + 6,
                    y = btnY,
                    width = halfW,
                    height = 20,
                    onClick = function()
                        pcall(m.setEnabled, not (ok and on))
                        s:rebuild()
                    end
                })
            end

            if m.reset then
                s:button({
                    text = "Reset",
                    x = rightX + 12 + halfW,
                    y = btnY,
                    width = halfW,
                    height = 20,
                    onClick = function()
                        pcall(m.reset)
                        s:rebuild()
                    end
                })
            end

            btnY = btnY + 26
            if m.openSettings then
                s:button({
                    text = "Open Customizer",
                    x = rightX + 6,
                    y = btnY,
                    width = halfW,
                    height = 20,
                    onClick = function() pcall(m.openSettings) end
                })
            end

            if m.openAdvanced then
                s:button({
                    text = "Advanced",
                    x = rightX + 12 + halfW,
                    y = btnY,
                    width = halfW,
                    height = 20,
                    onClick = function() pcall(m.openAdvanced) end
                })
            end
        end

        -- Bottom bar: Refresh, Import & Done (fixed at bottom, never overlaps)
        local botBtnW = 100
        local botGap = 10
        local botStartX = math.floor((sw - (botBtnW * 3 + botGap * 2)) * 0.5)
        s:button({
            text = "Refresh",
            x = botStartX,
            y = botY,
            width = botBtnW,
            height = 20,
            onClick = function() s:rebuild() end
        })
        s:button({
            text = "Import Mods",
            x = botStartX + botBtnW + botGap,
            y = botY,
            width = botBtnW,
            height = 20,
            onClick = function()
                if screens and type(screens.openMods) == "function" then
                    if not pcall(screens.openMods) then
                        chat.print("§c[Mod Menu] could not open the Mods menu here")
                    end
                else
                    chat.print("§c[Mod Menu] this build cannot open the Mods menu")
                end
            end
        })
        s:button({
            text = "Done",
            x = botStartX + (botBtnW + botGap) * 2,
            y = botY,
            width = botBtnW,
            height = 20,
            onClick = function() s:close() end
        })
    end,
    render = function(s, ctx, mouseX, mouseY, delta)
        local sw = ctx.width
        local sh = ctx.height
        local pad = 10
        local topY = 30
        local botY = sh - 28
        local paneH = math.max(60, botY - topY - 8)
        local leftW = math.floor((sw - pad * 3) * 0.42)
        local rightX = pad * 2 + leftW
        local rightW = sw - rightX - pad

        -- Left & Right dark Mod Menu panes
        ctx:rect(pad, topY, leftW, paneH, "#88000000")
        ctx:rect(pad, topY, leftW, 1, "#55FFFFFF")
        ctx:rect(rightX, topY, rightW, paneH, "#88000000")
        ctx:rect(rightX, topY, rightW, 1, "#55FFFFFF")

        local m = selectedMod
        if m then
            local ver = (m.version ~= "" and (" v" .. m.version) or "")
            ctx:text(m.name .. ver, rightX + 8, topY + 10, "#FFFFFF")
            ctx:text("ID: " .. m.id, rightX + 8, topY + 22, "#AAAAAA")
            if m.description ~= "" then
                ctx:text(m.description, rightX + 8, topY + 34, "#CCCCCC")
            end
        else
            ctx:text("No compatible mods found.", rightX + 8, topY + 12, "#AAAAAA")
        end
    end,
})

-- Public API exported for other mods (`mods.get("hud_manager")`)
local function openManager()
    ui.open(managerScreen)
end

local function registerMod(entry)
    local norm = normalizeEntry(entry)
    if not norm then return false end
    registeredMods[norm.id] = norm
    return true
end

local function unregisterMod(id)
    if type(id) == "string" then
        registeredMods[id] = nil
    end
end

mod.export = {
    apiVersion = 1,
    register = registerMod,
    unregister = unregisterMod,
    open = openManager,
    list = collectCompatibleMods,
}

-- Y just under the lowest widget on a game screen
local function bottomY(screen)
    local bottom = 0
    for _, w in ipairs(screen:widgets()) do
        if w.visible ~= false then
            local b = (w.y or 0) + (w.height or 20)
            if b > bottom then bottom = b end
        end
    end
    local y = bottom + 4
    if screen.height and y > screen.height - 24 then
        y = screen.height - 24
    end
    return y
end

-- Pause menu: "Mod Menu" right below "Save and Quit to Title"
on("screen_init", function(screen)
    if not screen or not screen.id then return end
    if screen.id == "pause" then
        screen:button({
            text = "Mod Menu",
            y = bottomY(screen),
            onClick = function()
                openManager()
            end
        })
    elseif screen.id == "options" or screen.id == "settings" then
        screen:button({
            text = "Mod Menu",
            onClick = function()
                openManager()
            end
        })
    end
end)

-- Rebindable keybind (default: M) so players can open the manager with one key
keys.bind({
    id = "open_hud_manager",
    label = "Open Mod Menu",
    default = "m",
    description = "Open the Mod Menu",
    onPress = function()
        openManager()
    end,
})

-- Fallback client command (/hm)
commands.register("hm", function()
    openManager()
end, "Open Mod Menu")
