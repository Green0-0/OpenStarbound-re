-- Draw handler of Magnetic Recall: a ring of motes that expands from the holder and fades.
-- Data: { seq, range, count }.

reDraw.define("magrecall", {
  init = function(self, env)
    self.seq = nil
    self.t = nil
  end,

  update = function(self, env, data, dt)
    if not data then
      self.seq = nil
      self.t = nil
      return
    end
    if data.seq ~= self.seq then
      self.seq = data.seq
      self.t = 0
    end
    if not self.t then return end
    self.t = self.t + dt
    local life = self.config.ringTime or 0.45
    local k = self.t / life
    if k >= 1 then
      self.t = nil
      return
    end
    local radius = (data.range or 12) * (1 - (1 - k) * (1 - k))
    local alpha = math.floor(255 * (1 - k))
    local n = 28
    for i = 1, n do
      local a = (i / n) * 2 * math.pi + env.time * 0.8
      local x, y = env.ownerPosition[1] + math.cos(a) * radius, env.ownerPosition[2] + math.sin(a) * radius
      local s = 0.0625 * (2 - k)
      env.addDrawable({ poly = {{-s, -s}, {s, -s}, {s, s}, {-s, s}}, position = {x, y}, color = {150, 220, 255, alpha}, fullbright = true }, "Overlay")
    end
    env.addLight({ position = env.ownerPosition, color = {math.floor(20 * (1 - k)), math.floor(50 * (1 - k)), math.floor(70 * (1 - k))} })
  end
})
