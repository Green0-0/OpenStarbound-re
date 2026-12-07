-- Trait leech_life: heals the holder for 1% of the health every hit of the weapon removes
-- from an enemy. Damage-over-time ticks and chain hits count (leeching never recurses).

reTraits.define("leech_life", {
  hitDealt = function(self, w, hit, atk)
    if hit.targetType == "other" then return end
    -- healthLost is what the target really lost (no overkill); fall back to the damage dealt
    local dealt = hit.healthLost
    if not dealt or dealt <= 0 then
      dealt = hit.killed and math.min(hit.damage, hit.healthBefore or hit.damage) or 0
    end
    if dealt <= 0 then return end
    status.modifyResource("health", dealt * (self.config.fraction or 0.01))
  end
})
