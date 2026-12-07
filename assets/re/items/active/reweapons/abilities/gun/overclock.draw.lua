-- Draw handler of Overclock: a small heat bar above the holder's gauges that drains while
-- the buff runs (orange, pulsing) and refills in blue while the rifle vents, plus a warm
-- light on the holder. Data: { seq, state = "hot" | "vent", duration }.

local PX = 0.125

local function rect(env, x, y, x0, y0, x1, y1, color)
  if x1 <= x0 then return end
  env.addDrawable({ poly = {{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}}, position = {x, y}, color = color, fullbright = true }, "Overlay")
end

reDraw.define("overclock", {
  init = function(self, env)
    self.seq = nil
    self.t = 0
  end,

  update = function(self, env, data, dt)
    if not data then
      self.seq = nil
      return
    end
    if data.seq ~= self.seq then
      self.seq = data.seq
      self.t = 0
    end
    self.t = self.t + dt
    local k = math.max(0, math.min(1, self.t / math.max(0.01, data.duration or 1)))
    local hot = data.state == "hot"
    if hot then
      local glow = math.floor(40 + 20 * math.sin(env.time * 14))
      env.addLight({ position = env.ownerPosition, color = {glow + 60, glow, 8} })
    end
    if not env.isLocal then return end

    local off = self.config.barOffset or {0, 2.75}
    local x = math.floor((env.ownerPosition[1] + off[1]) / PX + 0.5) * PX
    local y = math.floor((env.ownerPosition[2] + off[2]) / PX + 0.5) * PX
    local half, h = 10 * PX, 1 * PX
    rect(env, x, y, -half - PX, -h - PX, half + PX, h + PX, {18, 16, 26, 230})
    rect(env, x, y, -half, -h, half, h, {44, 40, 58, 255})
    if hot then
      local pulse = math.floor(30 * (0.5 + 0.5 * math.sin(env.time * 18)))
      rect(env, x, y, -half, -h, -half + 2 * half * (1 - k), h, {255, 140 + pulse, 40, 255})
    else
      rect(env, x, y, -half, -h, -half + 2 * half * k, h, {130, 200, 255, 255})
    end
  end
})
