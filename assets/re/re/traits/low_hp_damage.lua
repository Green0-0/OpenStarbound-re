-- Trait low_hp_damage: +50% damage while the holder is below 15% health.
-- Weapon context; computeDamage runs whenever an attack computes its damage.

reTraits.define("low_hp_damage", {
  computeDamage = function(self, w, d)
    if status.resourcePercentage("health") < (self.config.threshold or 0.15) then
      d.multiplier = d.multiplier * (self.config.multiplier or 1.5)
    end
  end
})
