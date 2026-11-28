-- name: My Mod
-- id: my-mod
-- version: 0.1.0
-- author: you
-- description: What this mod does.

-- main.lua runs once when the mod loads. Register everything here; after that
-- the game only calls the functions you registered.

settings.toggle("enabled", { label = "Enabled", default = true })

hud.add("my-mod", function(ctx)
  if not settings.enabled then return end
  if not player.exists() then return end
  ctx:text("Hello, " .. player.name(), 4, 4, "#55FF55")
end)
