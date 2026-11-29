-- name: Waypoints
-- id: waypoints
-- version: 1.5.0
-- author: MadanaSnake
-- description: Point and area waypoints (Shift+N), folders, beacon beams, faded area boxes and a paged manager.
local VERSION = "1.5.0"
local MAX_WAYPOINTS = 64
local PAGE_SIZE = 4

settings.toggle("enabled", { label = "Enabled", default = true, description = "Show waypoint markers." })
settings.toggle("showDistance", { label = "Distance", default = true, description = "Show how far each waypoint is." })
settings.toggle("edgeArrows", { label = "Edge arrows", default = true, description = "Point to waypoints that are off screen." })
settings.toggle("beams", { label = "Beacon beams", default = true, description = "Draw a beam of light over each waypoint." })
settings.toggle("highlight", { label = "Highlight near blocks", default = true, description = "Outline nearby point waypoints." })
settings.toggle("areaFill", { label = "Filled area boxes", default = true, description = "Draw area waypoints as a faded 3D block instead of a wireframe." })
settings.choice("marker", {
  label = "Marker",
  default = "Dot",
  options = { "Dot", "Compass", "Diamond", "Skull", "Star" },
  description = "What to draw at the waypoint.",
})
settings.choice("color", {
  label = "Marker color",
  default = "White",
  options = { "White", "Aqua", "Gold", "Red", "Green" },
  description = "Color of markers, beams and highlights.",
})
settings.choice("labelSize", {
  label = "Label size",
  default = "Small",
  options = { "Small", "Normal" },
  description = "Size of the waypoint names in the world.",
})
settings.toggle("deathWaypoint", { label = "Death waypoint", default = true, description = "Drop a waypoint where you die." })

local MARKER_IDS = {
  Compass = "minecraft:compass",
  Diamond = "minecraft:diamond",
  Skull = "minecraft:skeleton_skull",
  Star = "minecraft:nether_star",
}

local COLORS = {
  White = "#FFFFFFFF",
  Aqua = "#FF55FFFF",
  Gold = "#FFFFD700",
  Red = "#FFFF5555",
  Green = "#FF55FF55",
}

local function trim(text)
  return (tostring(text or ""):match("^%s*(.-)%s*$"))
end

local function list()
  if type(storage.wp) ~= "table" then storage.wp = {} end
  return storage.wp
end

local function fmtPos(x, y, z)
  return string.format("%d, %d, %d", math.floor(x), math.floor(y), math.floor(z))
end

local function shortDim(dim)
  return tostring(dim or "?"):gsub("minecraft:", "")
end

local function markerColor()
  return COLORS[settings.color or "White"] or COLORS.White
end

local function beamColor()
  return "#55" .. markerColor():sub(4)
end

local function getFolder()
  local f = trim(storage.folder or "General")
  if f == "" then return "General" end
  return f:sub(1, 16)
end

local function wpFolder(wp)
  return wp.folder or "General"
end

local function bounds(wp)
  if wp.x2 then
    return math.floor(math.min(wp.x, wp.x2)), math.floor(math.max(wp.x, wp.x2)),
      math.floor(math.min(wp.y, wp.y2)), math.floor(math.max(wp.y, wp.y2)),
      math.floor(math.min(wp.z, wp.z2)), math.floor(math.max(wp.z, wp.z2))
  end
  local bx, by, bz = math.floor(wp.x), math.floor(wp.y), math.floor(wp.z)
  return bx, bx, by, by, bz, bz
end

local function standingBlock()
  if player.blockPos then
    local x, y, z = player.blockPos()
    if x then return math.floor(x), math.floor(y), math.floor(z) end
  end
  local x, y, z = player.pos()
  if not x then return nil end
  return math.floor(x), math.floor(y), math.floor(z)
end

local function findByName(name)
  local want = string.lower(trim(name))
  local items = list()
  for i = 1, #items do
    if string.lower(items[i].name or "") == want then return i end
  end
end

local function removeAt(index)
  local items = list()
  if index and items[index] then
    table.remove(items, index)
    mod.save()
    return true
  end
  return false
end

local function removeNamed(name)
  local index = findByName(name)
  if index then return removeAt(index) end
  return false
end

local function addRaw(name, x, y, z, dim, extra)
  local items = list()
  removeNamed(name)
  if #items >= MAX_WAYPOINTS then table.remove(items, 1) end
  local wp = { name = name, x = x, y = y, z = z, dim = dim, folder = getFolder() }
  if extra then
    for key, value in pairs(extra) do wp[key] = value end
  end
  items[#items + 1] = wp
  mod.save()
  return #items
end

local function addHere(name)
  if not player.exists() then
    chat.print("§c[WP] not in a world")
    return nil
  end
  local x, y, z = standingBlock()
  if not x then return nil end
  name = trim(name)
  if name == "" then name = "Waypoint " .. (#list() + 1) end
  local index = addRaw(name, x, y, z, player.dimension() or "minecraft:overworld")
  chat.print(string.format("§a[WP] %s saved at %s [%s]", name, fmtPos(x, y, z), getFolder()))
  return index
end

local function addArea(name)
  local corner = storage.corner
  if type(corner) ~= "table" then
    chat.print("§c[WP] set a corner first: /wp corner (or the manager button)")
    return nil
  end
  if not player.exists() then
    chat.print("§c[WP] not in a world")
    return nil
  end
  local dim = player.dimension() or "minecraft:overworld"
  if corner.dim ~= dim then
    chat.print("§c[WP] the corner is in another dimension")
    storage.corner = nil
    return nil
  end
  local x, y, z = standingBlock()
  if not x then return nil end
  storage.corner = nil
  name = trim(name)
  if name == "" then name = "Area " .. (#list() + 1) end
  local index = addRaw(name, corner.x, corner.y, corner.z, dim, { x2 = x, y2 = y, z2 = z })
  chat.print(string.format("§a[WP] area %s saved from %s to %s [%s]", name, fmtPos(corner.x, corner.y, corner.z), fmtPos(x, y, z), getFolder()))
  return index
end

local pendingArea = nil
local cancelAreaSelect
local instantWaypoint
local shiftAreaCorner

cancelAreaSelect = function(silent)
  if not pendingArea then return end
  pendingArea = nil
  if not silent then chat.print("§7[WP] area corner cleared") end
end

local selected = nil
local page = 1
local waypointScreen

local function sortedEntries()
  local items = list()
  local entries = {}
  for i = 1, #items do entries[#entries + 1] = { index = i, wp = items[i] } end
  table.sort(entries, function(a, b)
    local fa = string.lower(wpFolder(a.wp))
    local fb = string.lower(wpFolder(b.wp))
    if fa == fb then return string.lower(a.wp.name or "") < string.lower(b.wp.name or "") end
    return fa < fb
  end)
  return entries
end

local function pageCount()
  return math.max(1, math.ceil(#sortedEntries() / PAGE_SIZE))
end

waypointScreen = ui.screen({
  title = "Waypoints",
  background = false,
  init = function(s)
    local field = s:textField({ hint = "Name (optional)", maxLength = 24 })
    s:button({
      text = "Add here",
      onClick = function()
        local index = addHere(field.value)
        if index then
          selected = index
          page = pageCount()
        end
        s:rebuild()
      end,
    })

    s:label({ text = "Shift+N twice in the world sets an area.", centered = true })

    local entries = sortedEntries()
    local pages = pageCount()
    if page > pages then page = pages end
    if page < 1 then page = 1 end

    if #entries == 0 then
      s:label({ text = "No waypoints yet. Add one where you stand.", centered = true })
    else
      local first = (page - 1) * PAGE_SIZE + 1
      local last = math.min(#entries, first + PAGE_SIZE - 1)
      for i = first, last do
        local entry = entries[i]
        local wp = entry.wp
        local prefix = (selected == entry.index) and "> " or ""
        local folder = wpFolder(wp)
        local tag = (folder ~= "General") and ("[" .. folder .. "] ") or ""
        local areaTag = wp.x2 and " (area)" or ""
        local index = entry.index
        s:button({
          text = prefix .. tag .. (wp.name or "?") .. "   " .. fmtPos(wp.x, wp.y, wp.z) .. areaTag,
          height = 20,
          onClick = function()
            selected = index
            s:rebuild()
          end,
        })
      end

      if pages > 1 then
        s:button({
          text = "Page " .. page .. "/" .. pages .. "  (tap to cycle)",
          height = 18,
          onClick = function()
            page = (page < pages) and (page + 1) or 1
            selected = nil
            s:rebuild()
          end,
        })
      end
    end

    s:button({
      text = "Delete selected",
      height = 18,
      onClick = function()
        local items = list()
        if selected and items[selected] then
          local name = items[selected].name
          removeAt(selected)
          selected = nil
          if page > pageCount() then page = pageCount() end
          chat.print("§a[WP] removed " .. tostring(name))
          s:rebuild()
        else
          chat.print("§c[WP] tap a waypoint first")
        end
      end,
    })
    s:button({ text = "Close", height = 18, onClick = function() s:close() end })
  end,
})

local function openList()
  ui.open(waypointScreen)
end

local function joinFrom(args, from)
  local parts = {}
  for i = from, #args do parts[#parts + 1] = args[i] end
  return table.concat(parts, " ")
end

commands.register("wp", function(args, raw)
  local sub = string.lower(args[1] or "")
  if sub == "" then
    openList()
  elseif sub == "add" then
    local name = joinFrom(args, 2)
    if name == "" then name = trim(raw):gsub("^[Aa][Dd][Dd]%s*", "") end
    addHere(name)
  elseif sub == "look" or sub == "instant" then
    instantWaypoint()
  elseif sub == "cancel" then
    if pendingArea then cancelAreaSelect() else chat.print("§7[WP] nothing to cancel") end
  elseif sub == "corner" or sub == "c1" then
    if string.lower(trim(args[2] or "")) == "clear" then
      storage.corner = nil
      chat.print("§a[WP] corner cleared")
      return
    end
    if not player.exists() then
      chat.print("§c[WP] not in a world")
      return
    end
    local x, y, z = standingBlock()
    if not x then return end
    storage.corner = { x = x, y = y, z = z, dim = player.dimension() or "minecraft:overworld" }
    chat.print(string.format("§e[WP] corner set at %s — walk and use /wp area <name>", fmtPos(x, y, z)))
  elseif sub == "area" then
    addArea(joinFrom(args, 2))
  elseif sub == "folder" then
    local name = trim(joinFrom(args, 2))
    if name == "" then
      chat.print("§7[WP] active folder: §f" .. getFolder())
    else
      storage.folder = name:sub(1, 16)
      chat.print("§a[WP] new waypoints go to folder §f" .. getFolder())
    end
  elseif sub == "folders" then
    local counts = {}
    for _, wp in ipairs(list()) do
      local f = wpFolder(wp)
      counts[f] = (counts[f] or 0) + 1
    end
    local any = false
    for name, count in pairs(counts) do
      any = true
      chat.print(string.format("§e%s §7(%d)", name, count))
    end
    if not any then chat.print("§7[WP] no folders yet") end
  elseif sub == "del" or sub == "delete" or sub == "remove" then
    local name = joinFrom(args, 2)
    if name == "" then
      chat.print("§c[WP] usage: /wp del <name>")
    elseif removeNamed(name) then
      chat.print("§a[WP] removed " .. name)
    else
      chat.print("§c[WP] no waypoint named " .. name)
    end
  elseif sub == "list" then
    local filter = trim(joinFrom(args, 2))
    local items = list()
    local shown = 0
    for i = 1, #items do
      local wp = items[i]
      if filter == "" or string.lower(wpFolder(wp)) == string.lower(filter) then
        shown = shown + 1
        local areaTag = wp.x2 and " (area)" or ""
        chat.print(string.format("§e%d. §f[%s] %s §7%s (%s)%s", i, wpFolder(wp), wp.name, fmtPos(wp.x, wp.y, wp.z), shortDim(wp.dim), areaTag))
      end
    end
    if shown == 0 then chat.print("§7[WP] no waypoints" .. (filter ~= "" and (" in " .. filter) or "")) end
  elseif sub == "clear" then
    storage.wp = {}
    storage.corner = nil
    pendingArea = nil
    selected = nil
    page = 1
    mod.save()
    chat.print("§a[WP] all waypoints cleared")
  else
    chat.print("§7[WP] /wp add <name> | /wp cancel | /wp corner | /wp area <name> | /wp folder <name> | /wp folders | /wp list [folder] | /wp del <name> | /wp clear")
  end
end, "Manage waypoints")

local function isAir(id)
  return not id or id == "minecraft:air" or id == "minecraft:cave_air" or id == "minecraft:void_air"
end

local function lookedBlock(maxDist)
  if not player.exists() then return nil end
  local ex, ey, ez = player.eyePos()
  if not ex then return nil end
  local yaw = math.rad(player.yaw() or 0)
  local pitch = math.rad(player.pitch() or 0)
  local cp = math.cos(pitch)
  local dx = -math.sin(yaw) * cp
  local dy = -math.sin(pitch)
  local dz = math.cos(yaw) * cp
  for t = 0.0, maxDist, 0.2 do
    local id = world.block(math.floor(ex + dx * t), math.floor(ey + dy * t), math.floor(ez + dz * t))
    if id and not isAir(id) then
      return math.floor(ex + dx * t), math.floor(ey + dy * t), math.floor(ez + dz * t)
    end
  end
  return nil
end

instantWaypoint = function()
  if not player.exists() then
    chat.print("§c[WP] not in a world")
    return
  end
  local shift = keys.isDown and (keys.isDown("left.shift") or keys.isDown("right.shift"))
  if shift then return shiftAreaCorner() end
  local x, y, z = lookedBlock(64)
  if not x then x, y, z = standingBlock() end
  if not x then return end
  local name = "WP " .. (#list() + 1)
  addRaw(name, x, y, z, player.dimension() or "minecraft:overworld")
  chat.print(string.format("§a[WP] %s at %s", name, fmtPos(x, y, z)))
end

shiftAreaCorner = function()
  local x, y, z = lookedBlock(64)
  if not x then x, y, z = standingBlock() end
  if not x then return end
  local dim = player.dimension() or "minecraft:overworld"
  if not pendingArea then
    pendingArea = { x = x, y = y, z = z, dim = dim, folder = getFolder() }
    chat.print(string.format("§e[WP] first corner %s — Shift+N on the opposite corner", fmtPos(x, y, z)))
    return
  end
  if pendingArea.dim ~= dim then
    pendingArea = nil
    chat.print("§c[WP] you changed dimensions — area cancelled")
    return
  end
  if pendingArea.x == x and pendingArea.y == y and pendingArea.z == z then
    chat.print("§c[WP] same block — move to the opposite corner and press Shift+N")
    return
  end
  local first = pendingArea
  pendingArea = nil
  local name = "Area " .. (#list() + 1)
  local previousFolder = getFolder()
  storage.folder = first.folder
  addRaw(name, first.x, first.y, first.z, dim, { x2 = x, y2 = y, z2 = z })
  storage.folder = previousFolder
  chat.print(string.format("§a[WP] %s saved from %s to %s [%s]", name, fmtPos(first.x, first.y, first.z), fmtPos(x, y, z), first.folder))
end

keys.bind({
  id = "waypoint_instant",
  label = "Instant waypoint",
  default = "n",
  description = "Drop a waypoint on the block you are looking at; hold Shift and press twice to mark an area",
  onPress = instantWaypoint,
})

keys.bind({
  id = "waypoints_open",
  label = "Open waypoints",
  default = "b",
  description = "Open the waypoint list",
  onPress = openList,
})

on("screen_open", function(e)
  if not settings.deathWaypoint then return end
  if not e or e.screen ~= "death" then return end
  if not player.exists() then return end
  local x, y, z = standingBlock()
  if not x then return end
  addRaw("Death", x, y, z, player.dimension() or "minecraft:overworld")
  chat.print(string.format("§c[WP] death point saved at %s", fmtPos(x, y, z)))
end)

local function placeLabel(x, y, width, placed)
  local ly = y - 4
  for _ = 1, 6 do
    local clash = false
    for _, r in ipairs(placed) do
      if math.abs(r.x - x) < math.max(width, 20) + 4 and math.abs(r.y - ly) < 10 then
        clash = true
        break
      end
    end
    if not clash then break end
    ly = ly + 11
  end
  placed[#placed + 1] = { x = x, y = ly }
  return ly
end

local function targetYaw(dx, dz)
  return math.atan(-dx, dz) * 180 / math.pi
end

local function chevron(ctx, x, y, dir, color)
  ctx:line(x, y - 4, x + dir * 6, y, color, 2)
  ctx:line(x + dir * 6, y, x, y + 4, color, 2)
end

local FILL_FACES = {
  { 1, 3, 4, 2, -1, 0, 0, "#30" },
  { 5, 6, 8, 7, 1, 0, 0, "#30" },
  { 1, 2, 6, 5, 0, -1, 0, "#24" },
  { 3, 7, 8, 4, 0, 1, 0, "#40" },
  { 1, 5, 7, 3, 0, 0, -1, "#30" },
  { 2, 4, 8, 6, 0, 0, 1, "#30" },
}

local function fillQuad(ctx, pts, color, height)
  local minY, maxY = math.huge, -math.huge
  for i = 1, 4 do
    local y = pts[i][2]
    if y < minY then minY = y end
    if y > maxY then maxY = y end
  end
  local y0 = math.max(0, math.floor(minY))
  local y1 = math.min(height - 1, math.ceil(maxY))
  if y1 < y0 then return end
  local step = ((y1 - y0) > 140) and 2 or 1
  for y = y0, y1, step do
    local xa, xb = math.huge, -math.huge
    for i = 1, 4 do
      local a, b = pts[i], pts[i % 4 + 1]
      if (a[2] <= y and b[2] > y) or (b[2] <= y and a[2] > y) then
        local x = a[1] + (b[1] - a[1]) * ((y - a[2]) / (b[2] - a[2]))
        if x < xa then xa = x end
        if x > xb then xb = x end
      end
    end
    if xa <= xb then ctx:line(xa, y, xb, y, color, step) end
  end
end

local function drawFilledArea(ctx, wp, color)
  local minX, maxX, minY, maxY, minZ, maxZ = bounds(wp)
  maxX, maxY, maxZ = maxX + 1, maxY + 1, maxZ + 1
  local cx, cy, cz = camera.pos()
  if not cx then return false end
  local p = {}
  for dx = 0, 1 do
    for dy = 0, 1 do
      for dz = 0, 1 do
        local px, py = camera.project(
          dx == 0 and minX or maxX,
          dy == 0 and minY or maxY,
          dz == 0 and minZ or maxZ
        )
        p[1 + dx * 4 + dy * 2 + dz] = px and { px, py } or nil
      end
    end
  end
  local midX, midY, midZ = (minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5
  local hx, hy, hz = (maxX - minX) * 0.5, (maxY - minY) * 0.5, (maxZ - minZ) * 0.5
  local rgb = color:sub(4)
  local projected, fronts = {}, {}
  for i = 1, #FILL_FACES do
    local face = FILL_FACES[i]
    local a, b, c, d = p[face[1]], p[face[2]], p[face[3]], p[face[4]]
    if a and b and c and d then
      local entry = { a, b, c, d, face[8] }
      projected[#projected + 1] = entry
      local nx, ny, nz = face[5], face[6], face[7]
      local fx, fy, fz = midX + nx * hx, midY + ny * hy, midZ + nz * hz
      if nx * (cx - fx) + ny * (cy - fy) + nz * (cz - fz) > 0 then
        fronts[#fronts + 1] = entry
      end
    end
  end
  local faces = (#fronts > 0) and fronts or projected
  for i = 1, #faces do
    local face = faces[i]
    fillQuad(ctx, { face[1], face[2], face[3], face[4] }, face[5] .. rgb, ctx.height)
  end
  return #faces > 0
end

local function drawHighlight(ctx, wp, color)
  if wp.x2 and settings.areaFill ~= false then return end
  local minX, maxX, minY, maxY, minZ, maxZ = bounds(wp)
  maxX, maxY, maxZ = maxX + 1, maxY + 1, maxZ + 1
  local corners = {}
  for dx = 0, 1 do
    for dy = 0, 1 do
      for dz = 0, 1 do
        local px, py = camera.project(
          dx == 0 and minX or maxX,
          dy == 0 and minY or maxY,
          dz == 0 and minZ or maxZ
        )
        if not px then return end
        corners[#corners + 1] = { px, py }
      end
    end
  end
  local edges = {
    { 1, 5 }, { 3, 7 }, { 2, 6 }, { 4, 8 },
    { 1, 3 }, { 2, 4 }, { 5, 7 }, { 6, 8 },
    { 1, 2 }, { 3, 4 }, { 5, 6 }, { 7, 8 },
  }
  local c = "#CC" .. color:sub(4)
  for _, edge in ipairs(edges) do
    local a, b = corners[edge[1]], corners[edge[2]]
    ctx:line(a[1], a[2], b[1], b[2], c, 1)
  end
end

hud.add("waypoints", function(ctx)
  if not settings.enabled or not player.exists() then return end
  local items = list()
  if #items == 0 then return end

  local dim = player.dimension()
  local cx, cy, cz = camera.pos()
  if not cx then return end
  local yaw = camera.yaw() or 0
  local w, h = ctx.width, ctx.height
  local color = markerColor()
  local bColor = beamColor()
  local iconId = MARKER_IDS[settings.marker or "Dot"]
  local leftN, rightN = 0, 0
  local placed = {}
  local nearest, nearestDist = nil, math.huge

  if settings.areaFill ~= false then
    for i = 1, #items do
      local wp = items[i]
      if wp.x2 and wp.dim == dim and type(wp.x) == "number" then
        drawFilledArea(ctx, wp, color)
      end
    end
  end

  for i = 1, #items do
    local wp = items[i]
    if wp.dim == dim and type(wp.x) == "number" then
      local minX, maxX, minY, maxY, minZ, maxZ = bounds(wp)
      local midX, midY, midZ
      if wp.x2 then
        midX = (minX + maxX + 1) * 0.5
        midY = (minY + maxY + 1) * 0.5
        midZ = (minZ + maxZ + 1) * 0.5
      else
        midX = minX + 0.5
        midY = minY + 0.5
        midZ = minZ + 0.5
      end
      local dx, dz = midX - cx, midZ - cz
      local dist = math.sqrt(dx * dx + (midY - cy) * (midY - cy) + dz * dz)
      if dist > 0.6 then
        if settings.beams ~= false and dist < 256 then
          local bx, by = camera.project(midX, maxY + 1, midZ)
          local tx, ty = camera.project(midX, maxY + 49, midZ)
          if bx and by and tx and ty then
            ctx:line(bx, by, tx, ty, bColor, 2)
          end
        end

        local radius = math.max((maxX - minX) * 0.5, (maxZ - minZ) * 0.5)
        local reach = math.min(128, 24 + radius)
        if dist < reach and dist < nearestDist then
          nearest = wp
          nearestDist = dist
        end

        local label = wp.name or "?"
        if settings.showDistance then label = label .. " " .. math.floor(dist + 0.5) .. "m" end
        local sx, sy = camera.project(midX, midY + 1.2, midZ)

        if sx and sy and sy > 10 and sy < h - 10 then
          if sx > 10 and sx < w - 10 then
            if iconId then
              ctx:item(iconId, math.floor(sx - 8), math.floor(sy - 8))
            else
              ctx:circle(sx, sy, 2.5, color, true)
            end
            local scale = (settings.labelSize == "Normal") and 1 or 0.75
            local tw = ctx:textWidth(label) * scale
            local lx = sx + 10
            if lx + tw > w - 2 then lx = sx - tw - 10 end
            local ly = placeLabel(lx, sy, tw, placed)
            if scale ~= 1 then
              ctx:push()
              ctx:translate(lx, ly)
              ctx:scale(scale)
              ctx:text(label, 0, 0, color, true)
              ctx:pop()
            else
              ctx:text(label, lx, ly, color, true)
            end
          elseif settings.edgeArrows then
            local right = sx > w / 2
            local n = right and rightN or leftN
            if right then rightN = rightN + 1 else leftN = leftN + 1 end
            local ax = right and (w - 10) or 10
            local ay = math.floor(h * 0.45) + n * 14
            chevron(ctx, ax, ay, right and 1 or -1, color)
            ctx:text(label, right and (ax - ctx:textWidth(label) - 8) or (ax + 8), ay - 4, color, true)
          end
        elseif settings.edgeArrows then
          local rel = (targetYaw(dx, dz) - yaw + 540) % 360 - 180
          local right = rel > 0
          local n = right and rightN or leftN
          if right then rightN = rightN + 1 else leftN = leftN + 1 end
          local ax = right and (w - 10) or 10
          local ay = math.floor(h * 0.45) + n * 14
          chevron(ctx, ax, ay, right and 1 or -1, color)
          ctx:text(label, right and (ax - ctx:textWidth(label) - 8) or (ax + 8), ay - 4, color, true)
        end
      end
    end
  end

  if settings.highlight ~= false and nearest then
    drawHighlight(ctx, nearest, color)
  end
end)

mod.export = {
  hudManager = {
    id = "waypoints",
    name = "Waypoints",
    version = VERSION,
    description = "Point and area waypoints, folders, beams and block highlights.",
    isEnabled = function() return settings.enabled ~= false end,
    setEnabled = function(value) settings.enabled = value == true end,
    openSettings = function() settings.open() end,
    openAdvanced = openList,
    reset = function()
      for _, key in ipairs({ "enabled", "showDistance", "edgeArrows", "beams", "highlight", "areaFill", "marker", "color", "labelSize", "deathWaypoint" }) do
        settings.reset(key)
      end
      storage.corner = nil
      selected = nil
      page = 1
    end,
  },
}