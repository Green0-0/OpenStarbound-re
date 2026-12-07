-- Trait kill_shield: defeating an enemy grants a shield of 10% of max health, up to 50% of
-- max health. Pool and rules: /re/traits/shield.lua.

require "/re/traits/shield.lua"

reTraits.define("kill_shield", {
  kill = function(self, w, hit, atk)
    if hit.targetType == "other" then return end
    reShield.grant(self.config.fraction or 0.1, self.config.cap or 0.5)
  end
})
