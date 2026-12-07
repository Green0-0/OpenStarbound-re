-- Trait energy_burn: primary attacks may pay half the energy they would gain from hitting
-- an enemy; if they do, they deal +50% damage.
--
-- Exactly: when a basic or charged attack starts (charged: at the release),
--   cost = costFraction (0.5) * atk.energyBudget * atk.energyMultiplier * stat(energyGain)
-- i.e. half of what the attack grants when all its hit slots land. If the weapon holds at
-- least `cost`, it is spent up front and atk.damageMultiplier is multiplied by 1.5 for the
-- whole attack (every hit, projectile and explosion of it). Otherwise nothing is spent and
-- the attack is normal. The attack still gains its usual energy on hit, so a boosted hit
-- nets half the usual gain and a boosted miss loses the cost.
-- atk.data.energyBurn holds the energy spent (nil when not boosted).

reTraits.define("energy_burn", {
  attackStart = function(self, w, atk)
    if atk.slot ~= "primary" or atk.kind == "trait" then return end
    local gain = (atk.energyBudget or 0) * (atk.energyMultiplier or 1) * w:stat("energyGain")
    local cost = gain * (self.config.costFraction or 0.5)
    if cost <= 0 then return end
    if not w:consumeEnergy(cost, "energy_burn") then return end
    atk.damageMultiplier = atk.damageMultiplier * (self.config.damageMultiplier or 1.5)
    atk.data.energyBurn = cost
  end
})
