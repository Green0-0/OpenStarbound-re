-- See re_ricochetmark.statuseffect. Outline only; the alpha breathes so it reads as a tag.

function init()
  script.setUpdateDelta(3)
  self.color = config.getParameter("color", "ffd054")
  self.rate = config.getParameter("pulseRate", 7)
  self.time = 0
  update(0)
end

function update(dt)
  self.time = self.time + dt
  local alpha = math.floor(150 + 90 * math.sin(self.time * self.rate))
  effect.setParentDirectives(string.format("border=1;%s%02x;%s00", self.color, alpha, self.color))
end

function uninit()
  effect.setParentDirectives("")
end
