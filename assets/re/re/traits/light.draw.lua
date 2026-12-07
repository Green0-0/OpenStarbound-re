-- Client draw handler of the trait light: a light on the holder that eases in while the
-- weapon attacks and out afterwards. data = { on = bool }.

reDraw.define("light", {
  init = function(self, env)
    self.level = 0
  end,

  update = function(self, env, data, dt)
    local target = data and data.on and 1 or 0
    local step = dt / math.max(0.01, self.config.fadeTime or 0.25)
    -- on quickly, off gently
    self.level = re.approach(self.level, target, target > self.level and step * 4 or step)
    if self.level <= 0.01 then return end
    local c = self.config.holderLight or {190, 180, 140}
    local k = self.level
    env.addLight({
      position = { env.ownerPosition[1], env.ownerPosition[2] },
      color = { math.floor(c[1] * k), math.floor(c[2] * k), math.floor(c[3] * k) }
    })
  end
})
