-- Trait kill_heal: defeating an enemy heals the holder for 20% of max health.
-- Any kill attributed to the weapon counts (direct hits, chain hits, damage over time).

reTraits.define("kill_heal", {
  kill = function(self, w, hit, atk)
    if hit.targetType == "other" then return end
    status.modifyResourcePercentage("health", self.config.fraction or 0.2)
  end
})
