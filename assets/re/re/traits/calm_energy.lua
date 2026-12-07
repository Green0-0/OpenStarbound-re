-- Trait calm_energy: +5 energy at the end of every full second in which the weapon does
-- not attack. "Attacking" is every state other than idle: press, charging, attack, charged
-- attack, secondary, recovery. Attacking resets the running second.

reTraits.define("calm_energy", {
  init = function(self, w)
    self.state.timer = 0
  end,

  update = function(self, w, dt)
    if w.state ~= "idle" then
      self.state.timer = 0
      return
    end
    local interval = self.config.interval or 1
    local t = self.state.timer + dt
    if t >= interval - 1e-6 then
      t = t - interval
      if t < 0 then t = 0 end
      w:addEnergy(self.config.energy or 5, "calm_energy")
    end
    self.state.timer = t
  end
})
