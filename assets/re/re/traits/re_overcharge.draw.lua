-- Draw handler of the Overcharge trait (animation script context, every client): the
-- overcharge cue ON the core's charge bar. Once the bar is full a second, hot fill grows
-- over it from the left while the extra damage builds (config.capTime x the charge
-- duration for the whole bar); at the cap the bar flashes, keeps a bright pulsing rim and
-- shows two end caps. Released overcharged, the fill bursts outward with the bar.
-- Reads the core parameter reCharge = { seq, state, progress, duration, over } and runs
-- its own clock exactly like the core bar does, so nothing extra is networked.
-- Geometry mirrors drawCharge in reweaponanimation.lua (bar 36 x 4 px at hud.chargeBarOffset).

local PX = 0.125
local LAYER = "Overlay+1"

local function rect(x, y, x0, y0, x1, y1, color, alpha)
  if x1 <= x0 or alpha <= 0 then return end
  localAnimator.addDrawable({
    poly = { {x0, y0}, {x1, y0}, {x1, y1}, {x0, y1} },
    position = {x, y},
    color = { color[1], color[2], color[3], math.floor(255 * re.clamp(alpha, 0, 1)) },
    fullbright = true
  }, LAYER)
end

reDraw.define("re_overcharge", {
  init = function(self, env)
    self.seq = nil
    self.t, self.d = 0, 1
    self.mode = nil
    self.maxT = nil
    self.endT = 0
    self.endFrac = 0
  end,

  update = function(self, env, data, dt)
    local charge = env.param("reCharge")
    if type(charge) == "table" and charge.seq ~= self.seq then
      self.seq = charge.seq
      if charge.state == "charging" then
        self.mode = "charging"
        self.d = math.max(0.01, charge.duration or 1)
        self.t = (charge.progress or 0) * self.d + (charge.over or 0)
        self.maxT = nil
      elseif charge.state == "release" and self.mode == "charging" then
        self.mode = "release"
        self.endT = 0
      else
        self.mode = nil
      end
    end
    if not self.mode then return end

    local c = self.config
    local hud = re.config().hud or {}
    local off = hud.chargeBarOffset or { 0, -3.25 }
    local x = math.floor(env.ownerPosition[1] / PX + 0.5) * PX + off[1]
    local y = math.floor(env.ownerPosition[2] / PX + 0.5) * PX + off[2]
    local color, maxColor = c.color or { 255, 84, 160 }, c.maxColor or { 255, 236, 250 }
    local cap = math.max(0.01, (c.capTime or 1) * self.d)
    local half, h = 18 * PX, 2 * PX

    if self.mode == "charging" then
      self.t = self.t + dt
      local frac = re.clamp((self.t - self.d) / cap, 0, 1)
      self.endFrac = frac
      if frac <= 0 then return end
      if frac >= 1 then
        self.maxT = (self.maxT or 0) + dt
        local flash = math.max(0, 1 - self.maxT / 0.25)
        local pulse = 0.5 + 0.5 * math.sin(self.maxT * 14)
        rect(x, y, -half, -h, half, h, color, 1)
        rect(x, y, -half, -h, half, h, maxColor, math.max(flash, 0.25 + 0.35 * pulse))
        -- bright rim one pixel outside the bar and two end caps
        local a = 0.55 + 0.45 * pulse
        rect(x, y, -half - PX, h + PX, half + PX, h + 2 * PX, maxColor, a)
        rect(x, y, -half - PX, -h - 2 * PX, half + PX, -h - PX, maxColor, a)
        rect(x, y, -half - 3 * PX, -h, -half - 2 * PX, h, maxColor, a)
        rect(x, y, half + 2 * PX, -h, half + 3 * PX, h, maxColor, a)
      else
        local edge = -half + 2 * half * frac
        rect(x, y, -half, -h, edge, h, color, 0.95)
        -- leading edge, snapped to a pixel
        local ex = math.floor(edge / PX + 0.5) * PX
        rect(x, y, ex - PX, -h - PX, ex, h + PX, maxColor, 0.9)
      end
    else
      -- release: the overcharge fill expands and fades with the bar (0.2 s like the core)
      self.endT = self.endT + dt
      local k = self.endT / 0.2
      if k >= 1 or self.endFrac <= 0 then
        self.mode = nil
        return
      end
      local s = 1 + 0.25 * re.ease.outCubic(k)
      local alpha = 1 - re.ease.inQuad(k)
      rect(x, y, -half * s, -h * s, (-half + 2 * half * self.endFrac) * s, h * s, self.endFrac >= 1 and maxColor or color, alpha)
    end
  end
})
