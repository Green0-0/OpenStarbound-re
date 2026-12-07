-- Trait hurt_energy: the weapon gains 20 energy when the holder takes damage, at most once
-- per second. Negated hits (counter stances) do not count: the core only reports real damage.

reTraits.define("hurt_energy", {
  init = function(self, w)
    self.state.readyAt = 0
  end,

  damageTaken = function(self, w, notification)
    if w.time < self.state.readyAt then return end
    self.state.readyAt = w.time + (self.config.cooldown or 1)
    w:addEnergy(self.config.energy or 20, "hurt_energy")
  end
})
