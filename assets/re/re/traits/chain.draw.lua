-- Client draw handler of the trait chain: short-lived lightning arcs between the hit
-- target and every chained target. data = { seq, links = { {x1, y1, x2, y2}, ... } };
-- a new seq starts new arcs, the handler animates them with its own clock.

local function rgba(c, a)
  return { c[1], c[2], c[3], math.floor(re.clamp(a, 0, 255)) }
end

reDraw.define("chain", {
  init = function(self, env)
    self.seq = nil
    self.first = true
    self.arcs = {}
  end,

  -- jagged path from a to b: inner points are pushed sideways, re-rolled a few times per arc
  jag = function(self, arc)
    local ax, ay, bx, by = arc.link[1], arc.link[2], arc.link[3], arc.link[4]
    local dx, dy = bx - ax, by - ay
    local len = math.sqrt(dx * dx + dy * dy)
    local n = math.max(3, math.min(10, math.floor(len / 1.1 + 0.5)))
    local nx, ny = 0, 0
    if len > 0.001 then nx, ny = -dy / len, dx / len end
    local points = { { ax, ay } }
    for i = 1, n - 1 do
      local t = i / n
      local off = (math.random() * 2 - 1) * math.min(0.7, 0.12 * len + 0.15)
      points[#points + 1] = { ax + dx * t + nx * off, ay + dy * t + ny * off }
    end
    points[#points + 1] = { bx, by }
    arc.points = points
  end,

  update = function(self, env, data, dt)
    local c = self.config
    if data and data.seq ~= self.seq then
      self.seq = data.seq
      -- data that was already there when this client first saw the weapon is old: skip it
      if not self.first then
        for _, link in ipairs(data.links or {}) do
          self.arcs[#self.arcs + 1] = { link = link, t = 0, reroll = 0 }
        end
        -- not positional: only the holder's own client plays it
        if c.sound and env.isLocal and #(data.links or {}) > 0 then pcall(env.playAudio, c.sound, 0, 0.5) end
      end
    end
    self.first = false

    local life = c.arcTime or 0.22
    local glow, core, lc = c.arcColor or {170, 225, 255}, c.arcCoreColor or {255, 255, 255}, c.lightColor or {70, 110, 150}
    for i = #self.arcs, 1, -1 do
      local arc = self.arcs[i]
      arc.t = arc.t + dt
      if arc.t >= life then
        table.remove(self.arcs, i)
      else
        arc.reroll = arc.reroll - dt
        if arc.reroll <= 0 or not arc.points then
          arc.reroll = 0.05
          self:jag(arc)
        end
        local fade = 1 - arc.t / life
        local points = arc.points
        for p = 1, #points - 1 do
          local line = { points[p], points[p + 1] }
          env.addDrawable({ line = line, width = 4, color = rgba(glow, 110 * fade), position = {0, 0}, fullbright = true }, "Overlay")
          env.addDrawable({ line = line, width = 1.5, color = rgba(core, 255 * fade), position = {0, 0}, fullbright = true }, "Overlay")
        end
        local k = fade
        local color = { math.floor(lc[1] * k), math.floor(lc[2] * k), math.floor(lc[3] * k) }
        env.addLight({ position = { arc.link[1], arc.link[2] }, color = color })
        env.addLight({ position = { arc.link[3], arc.link[4] }, color = color })
      end
    end
  end
})
