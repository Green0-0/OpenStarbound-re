-- Trait full_hp_damage: +40% damage while the holder is at full health.
-- Weapon context; computeDamage runs whenever an attack computes its damage.

reTraits.define("full_hp_damage", {
  computeDamage = function(self, w, d)
    if status.resourcePercentage("health") >= (self.config.threshold or 0.999) then
      d.multiplier = d.multiplier * (self.config.multiplier or 1.4)
    end
  end
})
