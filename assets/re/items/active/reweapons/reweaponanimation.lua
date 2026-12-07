-- re-weapon client animation script: world-space HUD (charge bar beneath the holder, the
-- weapon's energy gauge, ammo pips, secondary-ready indicator) and the draw handlers of
-- traits / abilities. Runs on every client that sees the holder; all data comes from the
-- master through scripted animation parameters (reweapon.lua: setAnim / setDrawData).
-- Sprite geometry is defined in hud/generate_hud.py. API: doc/combat/framework.md ("Drawing").

require "/scripts/re/util.lua"
require "/scripts/re/traits.lua"

reDraw = reDraw or {}
reDraw.handlers = reDraw.handlers or {}

-- reDraw.define("<trait id | ability type>", { init = function(self, env) end,
--                                               update = function(self, env, data, dt) end })
-- data is whatever the weapon script passed to w:setDrawData(key, data) (nil when unset).
function reDraw.define(key, def)
  reDraw.handlers[key] = def
end

local PX = 0.125

-- ------------------------------------------------------------------ small drawing kit

local alphaCache = {}
local function alphaDirective(a)
  local q = math.floor(re.clamp(a, 0, 1) * 15 + 0.5)
  local d = alphaCache[q]
  if not d then
    d = q >= 15 and "" or string.format("?multiply=ffffff%02x", q * 17)
    alphaCache[q] = d
  end
  return d
end

local function image(name, x, y, alpha, directives, scale)
  localAnimator.addDrawable({
    image = self.images .. name .. (directives or "") .. alphaDirective(alpha),
    position = {x, y}, centered = true, fullbright = true, scale = scale
  }, self.layer)
end

local function rect(x, y, x0, y0, x1, y1, color, alpha)
  if x1 <= x0 then return end
  localAnimator.addDrawable({
    poly = {{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}},
    position = {x, y},
    color = {math.floor(color[1]), math.floor(color[2]), math.floor(color[3]), math.floor(255 * re.clamp(alpha, 0, 1))},
    fullbright = true
  }, self.layer)
end

local function mix(a, b, t)
  return { re.lerp(t, a[1], b[1]), re.lerp(t, a[2], b[2]), re.lerp(t, a[3], b[3]) }
end

local function param(name, default)
  local v = animationConfig.animationParameter(name)
  if v == nil then return default end
  return v
end

-- ------------------------------------------------------------------ init

function init()
  local hud = re.config().hud or {}
  self.hud = hud
  self.images = hud.images or "/items/active/reweapons/hud/"
  self.layer = hud.layer or "Overlay"
  self.colors = hud.colors or {}
  self.time = 0

  self.charge = nil          -- { seq, mode, t, d, progress, fullT, endT, appear }
  self.chargeSeq = nil
  self.energyShown = nil
  self.energyTarget = nil
  self.readyPulse = 0
  self.wasReady = nil
  self.denySeq = nil
  self.denyT = 0
  self.ammoShown = nil
  self.ammoPop = {}
  self.idleTime = 0
  self.gaugeAlpha = 0

  self.isLocal = true
  pcall(function()
    if world.mainPlayer and entity and entity.id then self.isLocal = world.mainPlayer() == entity.id() end
  end)

  self.env = {
    time = 0, dt = 0, isLocal = self.isLocal,
    ownerPosition = {0, 0}, aimPosition = {0, 0}, facing = 1, armAngle = 0,
    category = (config.getParameter("reWeapon", {}) or {}).category,
    sprite = (config.getParameter("reWeapon", {}) or {}).sprite,
    addDrawable = function(drawable, layer) localAnimator.addDrawable(drawable, layer) end,
    addLight = function(light) localAnimator.addLightSource(light) end,
    spawnParticle = function(particle, position) localAnimator.spawnParticle(particle, position) end,
    playAudio = function(sound, loops, volume) return localAnimator.playAudio(sound, loops, volume) end,
    handPosition = function(offset) return activeItemAnimation.handPosition(offset) end,
    param = param
  }

  self.handlers = {}
  loadHandlers()
end

function loadHandlers()
  local wanted = {}
  for _, entry in ipairs(config.getParameter("reTraits", {}) or {}) do
    local id = type(entry) == "table" and entry.id or entry
    local def = id and reTraits.get(id)
    if def and def.animationScript then wanted[#wanted + 1] = { key = def.id, script = def.animationScript, config = def.config } end
  end
  local abilities = (config.getParameter("reWeapon", {}) or {}).abilities or {}
  for _, slot in ipairs({"basic", "charged", "secondary"}) do
    local a = abilities[slot]
    if a and a.animationScript then
      local key = a.type or string.match(a.script or "", "([^/]+)%.lua$")
      if key then wanted[#wanted + 1] = { key = key, script = a.animationScript, config = a } end
    end
  end
  for _, wnt in ipairs(wanted) do
    if re.try("draw script " .. wnt.script, require, wnt.script) then
      local def = reDraw.handlers[wnt.key]
      if def then
        local inst = setmetatable({ key = wnt.key, config = wnt.config }, { __index = def })
        if inst.init then re.try("draw " .. wnt.key .. ":init", inst.init, inst, self.env) end
        self.handlers[#self.handlers + 1] = inst
      else
        re.logOnce("drawdef:" .. wnt.key, "%s did not call reDraw.define('%s', ...)", wnt.script, wnt.key)
      end
    end
  end
end

-- ------------------------------------------------------------------ update

function update(dt)
  dt = dt or script.updateDt()
  self.time = self.time + dt
  localAnimator.clearDrawables()
  localAnimator.clearLightSources()

  local owner = activeItemAnimation.ownerPosition()
  local env = self.env
  env.time, env.dt = self.time, dt
  env.ownerPosition = owner
  env.aimPosition = activeItemAnimation.ownerAimPosition()
  env.facing = activeItemAnimation.ownerFacingDirection()
  env.armAngle = activeItemAnimation.ownerArmAngle()

  for i = 1, #self.handlers do
    local h = self.handlers[i]
    if h.update then
      local ok, err = pcall(h.update, h, env, animationConfig.animationParameter("reDraw_" .. h.key), dt)
      if not ok then re.logOnce("draw:" .. h.key .. tostring(err), "draw handler %s failed: %s", h.key, tostring(err)) end
    end
  end

  -- snap the HUD to world pixels so frame sprites and poly fills never shimmer apart
  local ax = math.floor(owner[1] / PX + 0.5) * PX
  local ay = math.floor(owner[2] / PX + 0.5) * PX

  drawCharge(ax, ay, dt)
  if self.isLocal then drawGauges(ax, ay, dt) end
end

-- ------------------------------------------------------------------ charge bar

local END_TIME = { release = 0.2, cancel = 0.16, interrupt = 0.42, abort = 0.0 }

function drawCharge(ax, ay, dt)
  local data = animationConfig.animationParameter("reCharge")
  if data and data.seq ~= self.chargeSeq then
    self.chargeSeq = data.seq
    if data.state == "charging" then
      self.charge = { mode = "charging", d = math.max(0.01, data.duration or 1), t = (data.progress or 0) * (data.duration or 1), appear = 0 }
    elseif self.charge then
      self.charge.mode = data.state
      self.charge.endT = 0
      self.charge.progress = data.progress or self.charge.progress or 0
    end
  end

  local c = self.charge
  if not c then return end
  local colors = self.colors
  local off = self.hud.chargeBarOffset or {0, -3.25}
  local x, y = ax + off[1], ay + off[2]
  local alpha, scale, fillColor, flash = 1, 1, colors.charge, 0

  if c.mode == "charging" then
    c.t = c.t + dt
    c.appear = math.min(1, c.appear + dt / 0.1)
    c.progress = math.min(1, c.t / c.d)
    alpha = c.appear
    y = y - (1 - re.ease.outCubic(c.appear)) * 3 * PX
    if c.progress >= 1 then
      c.fullT = (c.fullT or 0) + dt
      -- white pop when the charge completes, then a slow breathing pulse
      flash = math.max(0, 1 - c.fullT / 0.22)
      local pulse = 0.5 + 0.5 * math.sin(c.fullT * 9)
      fillColor = mix(colors.charge, colors.chargeFull, math.max(flash, 0.25 + 0.3 * pulse))
      image("chargeglow.png", x, y, 0.45 + 0.4 * pulse + 0.15 * flash)
    else
      fillColor = mix(colors.chargePartial or colors.charge, colors.charge, c.progress)
    end
  else
    local total = END_TIME[c.mode] or 0
    c.endT = (c.endT or 0) + dt
    if c.endT >= total then
      self.charge = nil
      return
    end
    local k = c.endT / total
    if c.mode == "release" then
      fillColor = colors.chargeFull
      alpha = 1 - re.ease.inQuad(k)
      scale = 1 + 0.25 * re.ease.outCubic(k)
      image("chargeglow.png", x, y, alpha)
    elseif c.mode == "interrupt" then
      fillColor = colors.interrupt
      alpha = 1 - re.ease.inCubic(k)
      -- decaying horizontal shake, quantised to whole pixels
      local shake = math.sin(c.endT * 75) * 3 * (1 - k)
      x = x + math.floor(shake + 0.5) * PX
    else
      fillColor = mix(colors.charge, colors.back, 0.5)
      alpha = 1 - k
      y = y - re.ease.outQuad(k) * 2 * PX
    end
  end

  local progress = c.progress or 0
  local tint = c.mode == "interrupt" and "?multiply=ff8080ff" or nil
  image("chargeframe.png", x, y, alpha, tint, scale)
  local half = 18 * PX * scale
  local h = 2 * PX * scale
  rect(x, y, -half, -h, -half + 2 * half * progress, h, fillColor, alpha)
  if flash > 0 then rect(x, y, -half, -h, half, h, colors.chargeFull, alpha * flash * 0.8) end
  image("chargegloss.png", x, y, alpha, nil, scale)
end

-- ------------------------------------------------------------------ energy / ammo gauges

function drawGauges(ax, ay, dt)
  local colors = self.colors
  local energy = param("reEnergy")
  local energyMax = param("reEnergyMax")
  if not energy or not energyMax or energyMax <= 0 then return end
  local cost = param("reCost", 0)
  local ammo, ammoMax = param("reAmmo", 0), param("reAmmoMax", 0)
  local busy = param("reBusy", false)

  -- eased display value; the gap to the real value is drawn as a white (gain) or dim (spend) trail
  if not self.energyShown then self.energyShown = energy end
  if self.energyTarget ~= energy then
    self.energyTarget = energy
    self.idleTime = 0
  end
  self.energyShown = self.energyShown + (energy - self.energyShown) * math.min(1, dt * 10)
  if math.abs(self.energyShown - energy) < 0.05 then self.energyShown = energy end

  if self.ammoShown ~= ammo then
    if self.ammoShown and ammo > self.ammoShown then
      for i = self.ammoShown + 1, ammo do self.ammoPop[i] = 0.25 end
    end
    self.ammoShown = ammo
    self.idleTime = 0
  end

  local ready = cost > 0 and energy + 0.05 >= cost
  if self.wasReady ~= nil and ready and not self.wasReady then self.readyPulse = 0.35 end
  self.wasReady = ready
  self.readyPulse = math.max(0, self.readyPulse - dt)

  local deny = param("reDeny", 0)
  if self.denySeq ~= nil and deny ~= self.denySeq then
    self.denyT = 0.3
    self.idleTime = 0
  end
  self.denySeq = deny
  self.denyT = math.max(0, self.denyT - dt)

  -- visibility: full while anything happens, dim when idle, hidden when idle and full
  if busy or self.charge then self.idleTime = 0 else self.idleTime = self.idleTime + dt end
  local full = energy >= energyMax - 0.05 and (ammoMax <= 0 or ammo >= ammoMax)
  local target = 1
  if self.idleTime > (self.hud.idleFadeDelay or 2.5) then target = full and 0 or 0.55 end
  local step = dt / (self.hud.fadeTime or 0.35)
  self.gaugeAlpha = re.approach(self.gaugeAlpha, target, target > self.gaugeAlpha and step * 3 or step)
  local alpha = self.gaugeAlpha
  if alpha <= 0.01 then return end

  -- energy bar
  local off = self.hud.energyOffset or {0, -4.375}
  local x, y = ax + off[1] + 4 * PX, ay + off[2]
  if self.denyT > 0 then
    x = x + math.floor(math.sin(self.denyT * 70) * 2 * (self.denyT / 0.3) + 0.5) * PX
  end
  local half, h = 14 * PX, 1 * PX
  local shownF = re.clamp(self.energyShown / energyMax, 0, 1)
  local realF = re.clamp(energy / energyMax, 0, 1)
  local fill = ready and colors.energyReady or colors.energy
  if cost > 0 and not ready then fill = mix(colors.energyLow or colors.energy, colors.energy, realF) end
  if self.denyT > 0 then fill = mix(fill, colors.interrupt, self.denyT / 0.3) end

  image("energyframe.png", x, y, alpha, self.denyT > 0 and "?multiply=ff9090ff" or nil)
  local lo, hi = math.min(shownF, realF), math.max(shownF, realF)
  rect(x, y, -half, -h, -half + 2 * half * lo, h, fill, alpha)
  if hi > lo then
    local trail = realF > shownF and colors.energyGain or colors.interrupt
    rect(x, y, -half + 2 * half * lo, -h, -half + 2 * half * hi, h, trail, alpha * 0.9)
  end
  if cost > 0 and cost < energyMax - 0.05 then
    -- notch at the secondary cost
    local nx = -half + 2 * half * (cost / energyMax)
    rect(x, y, nx - 0.5 * PX, -h, nx + 0.5 * PX, h, colors.outline, alpha * 0.75)
  end
  image("energygloss.png", x, y, alpha)

  -- secondary-ready diamond, left of the bar
  if cost > 0 then
    local pulse = self.readyPulse / 0.35
    local dx = x - half - 6.5 * PX
    if ready then
      image("ready_on.png", dx, y, alpha, nil, 1 + 0.8 * re.ease.outCubic(pulse))
      if pulse > 0 then image("ready_on.png", dx, y, alpha * pulse * 0.6, "?brightness=80", 1 + 1.6 * (1 - pulse)) end
    else
      image("ready_off.png", dx, y, alpha, self.denyT > 0 and "?multiply=ff6060ff" or nil)
    end
  end

  -- ammo: pips up to 16 rounds, rows of small ticks up to 60 (2 rows to 40, then 3), a bar
  -- beyond that. An empty gun blinks red.
  if ammoMax > 0 then
    local aoff = self.hud.ammoOffset or {0, -5.25}
    local px, py = ax + aoff[1], ay + aoff[2]
    local emptyBlink = ammo <= 0 and (0.5 + 0.5 * math.sin(self.time * 12)) or 0
    if ammoMax <= 16 then
      local spacing = 5 * PX
      local startX = px - spacing * (ammoMax - 1) / 2
      local emptyTint = emptyBlink > 0.5 and "?multiply=ff7070ff" or nil
      for i = 1, ammoMax do
        local pop = self.ammoPop[i]
        local s = 1
        if pop then
          pop = pop - dt
          self.ammoPop[i] = pop > 0 and pop or nil
          s = 1 + 0.7 * math.max(0, pop) / 0.25
        end
        if i <= ammo then
          image("ammopip.png", startX + (i - 1) * spacing, py, alpha, nil, s)
        else
          image("ammopip_empty.png", startX + (i - 1) * spacing, py, alpha, emptyTint, s)
        end
      end
    elseif ammoMax <= 60 then
      -- every round stays countable: 2 px ticks, 3 px pitch, rows fill left to right, top first
      local rows = ammoMax <= 40 and 2 or 3
      local perRow = math.ceil(ammoMax / rows)
      local pitch, tw = 3 * PX, 2 * PX
      local left = -(perRow * pitch - PX) / 2
      left = math.floor(left / PX + 0.5) * PX
      local emptyColor = colors.ammoEmpty or {70, 62, 60}
      if emptyBlink > 0 then emptyColor = mix(emptyColor, colors.interrupt or {235, 64, 64}, 0.7 * emptyBlink) end
      for r = 0, rows - 1 do
        local count = math.min(perRow, ammoMax - r * perRow)
        local ry = py - PX - r * 4 * PX      -- one pixel of air under the energy bar
        rect(px, ry, left - PX, -2 * PX, left + count * pitch, 3 * PX, colors.outline or {18, 16, 26}, alpha)
        for i = 0, count - 1 do
          local index = r * perRow + i + 1
          local color = index <= ammo and (colors.ammo or {255, 214, 110}) or emptyColor
          local pop = self.ammoPop[index]
          if pop then
            pop = pop - dt
            self.ammoPop[index] = pop > 0 and pop or nil
            color = mix(color, colors.chargeFull or {255, 255, 255}, math.max(0, pop) / 0.25)
          end
          local x0 = left + i * pitch
          rect(px, ry, x0, -PX, x0 + tw, 2 * PX, color, alpha)
        end
      end
    else
      image("energyframe.png", px, py, alpha)
      rect(px, py, -half, -h, -half + 2 * half * re.clamp(ammo / ammoMax, 0, 1), h, colors.ammo, alpha)
      image("energygloss.png", px, py, alpha)
    end
  end
end
