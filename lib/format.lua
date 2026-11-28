-- Text helpers. main.lua loads this with require("lib.format"), which looks
-- for lib/format.lua inside the mod package.

local format = {}

local COMPASS = {
  north = "N",
  south = "S",
  east = "E",
  west = "W",
}

function format.position(x, y, z, facing)
  local arrow = COMPASS[facing] or "?"
  return string.format("X %.1f  Y %.1f  Z %.1f  %s", x, y, z, arrow)
end

-- "minecraft:stony_shore" -> "Stony Shore"
function format.biome(biome)
  local name = biome:match(":(.+)$") or biome
  name = name:gsub("_", " ")
  return (name:gsub("%S+", function(word)
    return word:sub(1, 1):upper() .. word:sub(2)
  end))
end

return format
