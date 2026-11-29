-- name: Smooth Zoom
-- id: smooth_zoom
-- version: 2.3.0
-- author: MadanaSnake
-- description: Hold C to zoom. Scroll to change it. Ease in, ease out, presets and a zoom indicator.

-- The fov option only takes whole numbers from 30 to 110, so 30 is as far as the
-- engine zooms on its own. Past that the frame is magnified in WebGL.

local VERSION = "2.3.0"
local FOV_MIN = 30
local FOV_MAX = 110
local ZOOM_MIN = 1.25
local ZOOM_HARD_MAX = 20
local EASE_SCROLL = 0.12
local EASE_DEFAULT_IN = 0.22
local EASE_DEFAULT_OUT = 0.26
local PRESET_DEFAULT = 4
local PRESET_MIN = 1.25

settings.toggle("enabled", {
  label = "Enabled",
  default = true,
  description = "Turn Smooth Zoom on or off.",
})

settings.toggle("optical", {
  label = "Magnify past 30 FOV",
  default = true,
  description = "Zoom past the fov limit by magnifying the frame.",
})

settings.choice("preset", {
  label = "Preset",
  options = { "2x", "3x", "4x", "5x", "6x", "8x", "10x" },
  default = "4x",
  description = "Zoom level when you press the key.",
})

settings.slider("maxZoom", {
  label = "Max zoom",
  min = 2,
  max = ZOOM_HARD_MAX,
  step = 0.5,
  default = 10,
  description = "Highest zoom the wheel can reach.",
})

settings.slider("easeIn", {
  label = "Ease in",
  min = 0.05,
  max = 0.8,
  step = 0.01,
  default = EASE_DEFAULT_IN,
  description = "Seconds to reach full zoom.",
})

settings.slider("easeOut", {
  label = "Ease out",
  min = 0.05,
  max = 0.8,
  step = 0.01,
  default = EASE_DEFAULT_OUT,
  description = "Seconds to zoom back out.",
})

settings.toggle("indicator", {
  label = "Indicator",
  default = true,
  description = "Show the zoom level below the crosshair.",
})

local active = false
local restoring = false
local baseFov = 70
local zoom = 1
local mag = 1
local fromZoom = 1
local toZoom = 1
local progress = 1
local duration = EASE_DEFAULT_IN

local function clamp(n, lo, hi)
  if n < lo then return lo elseif n > hi then return hi end
  return n
end

local function numberSetting(key, fallback)
  local v = tonumber(settings[key])
  if not v then return fallback end
  return v
end

local function maxZoom()
  return clamp(numberSetting("maxZoom", 10), ZOOM_MIN, ZOOM_HARD_MAX)
end

local function presetZoom()
  local text = tostring(settings.preset or (PRESET_DEFAULT .. "x"))
  local value = tonumber(text:match("[%d%.]+"))
  if not value then return PRESET_DEFAULT end
  return clamp(value, PRESET_MIN, ZOOM_HARD_MAX)
end

local function easeIn()
  return clamp(numberSetting("easeIn", EASE_DEFAULT_IN), 0.02, 2)
end

local function easeOut()
  return clamp(numberSetting("easeOut", EASE_DEFAULT_OUT), 0.02, 2)
end

local function fovNow()
  return tonumber(game.option("fov")) or 70
end

local function setFov(n)
  game.setOption("fov", clamp(math.floor(n + 0.5), FOV_MIN, FOV_MAX))
end

local function ease(a, b, p)
  local k = p * p * (3 - 2 * p)
  return a + (b - a) * k
end

local function applyZoom(z)
  if z < 1.0005 then z = 1 end
  zoom = z

  local f = baseFov / z
  if f < FOV_MIN then f = FOV_MIN end
  local shown = clamp(math.floor(f + 0.5), FOV_MIN, FOV_MAX)
  game.setOption("fov", shown)

  if shown > FOV_MIN then
    mag = 1
  else
    mag = z * shown / baseFov
    if mag < 1.0005 then mag = 1 end
  end
end

local function tween(to, seconds)
  fromZoom = zoom
  toZoom = to
  progress = 0
  duration = seconds
end

local function stopZoom()
  if not active then return end
  active = false
  restoring = true
  tween(1, easeOut())
end

local function startZoom()
  if settings.enabled == false then return end
  if active or not player.exists() then return end
  if restoring then
    fromZoom = zoom
  else
    baseFov = fovNow()
    zoom = 1
    fromZoom = 1
  end
  restoring = false
  active = true
  local target = tonumber(storage.zoom) or presetZoom()
  tween(clamp(target, ZOOM_MIN, maxZoom()), easeIn())
end

keys.bind({
  id = "smooth_zoom",
  label = "Zoom",
  default = "c",
  description = "Hold to zoom. Scroll while zoomed to change it.",
  onPress = startZoom,
  onRelease = stopZoom,
})

on("mouse_scroll", function(e)
  if not active then return end
  if e and e.cancel then e:cancel() end

  local step = tonumber(e and e.dy) or 0
  if step == 0 then return end
  if step > 4 then step = 4 elseif step < -4 then step = -4 end

  local current = tonumber(storage.zoom) or presetZoom()
  local nextZoom = clamp(math.floor(current * (1.12 ^ step) * 100 + 0.5) / 100, ZOOM_MIN, maxZoom())
  storage.zoom = nextZoom
  tween(nextZoom, EASE_SCROLL)
end)

-- Magnifier: draw the world frame into our own texture with zoomed-in texture
-- coordinates, then put it back over the game's target.
local VS = [[#version 300 es
in vec2 aPos;
out vec2 vUV;
void main() {
  vUV = aPos * 0.5 + 0.5;
  gl_Position = vec4(aPos, 0.0, 1.0);
}]]

local FS_ZOOM = [[#version 300 es
precision mediump float;
in vec2 vUV;
uniform sampler2D uTex;
uniform float uZoom;
out vec4 fragColor;
void main() {
  vec2 uv = vec2(0.5) + (vUV - vec2(0.5)) / uZoom;
  fragColor = texture(uTex, uv);
}]]

local FS_COPY = [[#version 300 es
precision mediump float;
in vec2 vUV;
uniform sampler2D uTex;
out vec4 fragColor;
void main() {
  fragColor = texture(uTex, vUV);
}]]

local glReady = false
local glBroken = false
local glMode = "tex"
local lastError = nil
local reported = false

local zoomProg, copyProg, quad
local zoomTex, zoomFbo, texW, texH
local scratchTex, scratchW, scratchH
local zoomTexLoc, zoomAmountLoc, copyTexLoc
local zoomPos, copyPos

local function glSetup()
  if glReady or glBroken then return end
  if not gl or type(gl.available) ~= "function" then
    glBroken = true
    lastError = "this build has no gl table"
    return
  end

  local ok, err = pcall(function()
    if not gl.available() then error("gl.available() is false") end
    zoomProg = gl.program(VS, FS_ZOOM)
    copyProg = gl.program(VS, FS_COPY)
    zoomPos = gl.getAttribLocation(zoomProg, "aPos")
    copyPos = gl.getAttribLocation(copyProg, "aPos")
    zoomTexLoc = gl.getUniformLocation(zoomProg, "uTex")
    zoomAmountLoc = gl.getUniformLocation(zoomProg, "uZoom")
    copyTexLoc = gl.getUniformLocation(copyProg, "uTex")
    quad = gl.createBuffer()
    gl.bindBuffer(gl.ARRAY_BUFFER, quad)
    gl.bufferData(gl.ARRAY_BUFFER, gl.f32{ -1, -1, 1, -1, -1, 1, 1, 1 }, gl.STATIC_DRAW)
    zoomTex = gl.createTexture()
    zoomFbo = gl.createFramebuffer()
    scratchTex = gl.createTexture()
  end)

  if not ok then
    glBroken = true
    lastError = tostring(err)
    return
  end
  glReady = true
end

local function setLinear()
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
end

local function allocTarget(w, h)
  local ok = pcall(function()
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, nil)
  end)
  if ok then return true end

  if type(gl.u8) == "function" then
    ok = pcall(function()
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, gl.u8(w * h * 4))
    end)
    if ok then return true end
  end

  if type(gl.texStorage2D) == "function" then
    ok = pcall(function()
      gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, w, h)
    end)
    if ok then return true end
  end
  return false
end

local function drawQuad(loc)
  gl.bindBuffer(gl.ARRAY_BUFFER, quad)
  gl.enableVertexAttribArray(loc)
  gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0)
  gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4)
end

local function drawMagnified(view, amount)
  local w, h = view.width, view.height
  if not w or not h or w <= 0 or h <= 0 then return end

  local ok, err = pcall(function()
    if w ~= texW or h ~= texH then
      gl.bindTexture(gl.TEXTURE_2D, zoomTex)
      if not allocTarget(w, h) then error("cannot allocate the zoom texture") end
      setLinear()
      gl.bindFramebuffer(gl.FRAMEBUFFER, zoomFbo)
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, zoomTex, 0)
      if gl.checkFramebufferStatus(gl.FRAMEBUFFER) ~= gl.FRAMEBUFFER_COMPLETE then
        error("framebuffer is not complete")
      end
      texW, texH = w, h
      -- mainFramebuffer() hands back the game's target; it does not bind it.
      gl.bindFramebuffer(gl.FRAMEBUFFER, gl.mainFramebuffer())
    end

    local source
    if glMode == "tex" then
      if type(gl.gameTexture) == "function" then
        local got, tex = pcall(gl.gameTexture, "color")
        if got and type(tex) == "number" and tex > 0 then
          source = tex
        else
          glMode = "copy"
        end
      else
        glMode = "copy"
      end
    end

    if glMode == "copy" then
      gl.bindTexture(gl.TEXTURE_2D, scratchTex)
      if scratchW ~= w or scratchH ~= h then
        gl.copyTexImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 0, 0, w, h, 0)
        setLinear()
        scratchW, scratchH = w, h
      elseif type(gl.copyTexSubImage2D) == "function" then
        gl.copyTexSubImage2D(gl.TEXTURE_2D, 0, 0, 0, 0, 0, w, h)
      else
        gl.copyTexImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 0, 0, w, h, 0)
      end
      source = scratchTex
    end

    gl.disable(gl.DEPTH_TEST)
    gl.disable(gl.BLEND)
    gl.disable(gl.CULL_FACE)
    gl.disable(gl.SCISSOR_TEST)
    gl.disable(gl.STENCIL_TEST)
    gl.depthMask(false)
    gl.colorMask(true, true, true, true)

    gl.bindFramebuffer(gl.FRAMEBUFFER, zoomFbo)
    gl.viewport(0, 0, w, h)
    gl.useProgram(zoomProg)
    gl.activeTexture(gl.TEXTURE0)
    gl.bindTexture(gl.TEXTURE_2D, source)
    gl.uniform1i(zoomTexLoc, 0)
    gl.uniform1f(zoomAmountLoc, amount)
    drawQuad(zoomPos)

    gl.bindFramebuffer(gl.FRAMEBUFFER, gl.mainFramebuffer())
    gl.viewport(0, 0, w, h)
    gl.useProgram(copyProg)
    gl.bindTexture(gl.TEXTURE_2D, zoomTex)
    gl.uniform1i(copyTexLoc, 0)
    drawQuad(copyPos)
  end)

  if not ok then
    glBroken = true
    lastError = tostring(err)
  end
end

on("render_world", function(view)
  if not settings.optical then return end
  if not glReady and not glBroken then glSetup() end
  if not glReady then return end
  if mag > 1.01 then drawMagnified(view, mag) end
end)

local function noteFailure()
  if reported or not active or not glBroken then return end
  reported = true
  local message = "v" .. VERSION .. " magnifier failed: " .. tostring(lastError)
  pcall(chat.print, "§c[Zoom] " .. message)
  pcall(ui.notify, "Zoom", message)
end

if type(settings.onChange) == "function" then
  settings.onChange(function(key)
    if key == "enabled" then
      if settings.enabled == false and active then stopZoom() end
    elseif key == "preset" then
      storage.zoom = clamp(presetZoom(), ZOOM_MIN, maxZoom())
      if active then tween(storage.zoom, easeIn()) end
    elseif key == "maxZoom" then
      local limit = maxZoom()
      local current = tonumber(storage.zoom) or presetZoom()
      if current > limit then storage.zoom = limit end
      if active then tween(clamp(zoom, ZOOM_MIN, limit), EASE_SCROLL) end
    end
  end)
end

local function zoomLabel(z)
  if math.abs(z - math.floor(z + 0.5)) < 0.05 then
    return string.format("%dx", math.floor(z + 0.5))
  end
  return string.format("%.1fx", z)
end

hud.add("smooth_zoom_indicator", function(ctx)
  if not settings.indicator or zoom < 1.02 then return end
  if not active and not restoring then return end

  local fade = 1
  if not active then fade = 1 - progress end
  if fade <= 0.02 then return end

  local text = zoomLabel(zoom)
  local width = ctx:textWidth(text)
  local x = math.floor(ctx.width / 2 - width / 2)
  local y = math.floor(ctx.height / 2) + 8

  local alpha = math.floor(clamp(fade, 0, 1) * 255)
  ctx:text(text, x + 1, y + 1, string.format("#%02X000000", math.floor(alpha * 0.6)))
  ctx:text(text, x, y, string.format("#%02XFFFFFF", alpha))
end)

on("frame", function(dt)
  if not active and not restoring then return end
  progress = math.min(1, progress + (tonumber(dt) or 0) / duration)
  applyZoom(ease(fromZoom, toZoom, progress))

  if progress >= 1 and restoring then
    restoring = false
    zoom = 1
    mag = 1
    setFov(baseFov)
  end
  noteFailure()
end)

commands.register("zoom", function(args)
  local state = "not set up yet"
  if glBroken then
    state = "failed: " .. tostring(lastError)
  elseif glReady then
    state = "ready (" .. glMode .. ")"
  end
  chat.print("§e[Zoom] v" .. VERSION)
  chat.print(string.format("§7fov %s  zoom %.2fx  max %.1fx  magnify %.2fx", tostring(game.option("fov")), zoom, maxZoom(), mag))
  chat.print("§7gl: " .. state)
end, "Show zoom state")

local function restoreNow()
  if active or restoring or zoom ~= 1 then
    active = false
    restoring = false
    zoom = 1
    mag = 1
    setFov(baseFov)
  end
end

-- Show up in the Mod Menu, with a toggle, its settings page and a reset.
mod.export = {
  hudManager = {
    id = "smooth_zoom",
    name = "Smooth Zoom",
    version = VERSION,
    description = "Hold C to zoom, scroll to change it.",
    isEnabled = function()
      return settings.enabled ~= false
    end,
    setEnabled = function(value)
      settings.enabled = value == true
    end,
    openSettings = function()
      settings.open()
    end,
    reset = function()
      for _, key in ipairs({ "enabled", "optical", "preset", "maxZoom", "easeIn", "easeOut", "indicator" }) do
        settings.reset(key)
      end
      storage.zoom = nil
    end,
  },
}

on("unload", restoreNow)
on("world_leave", restoreNow)
on("screen_open", stopZoom)
