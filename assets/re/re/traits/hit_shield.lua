-- Trait hit_shield: hitting an enemy grants a shield of 2% of max health, up to 20% of max
-- health, at most once per second. Pool and rules: /re/traits/shield.lua.
-- Only direct, damaging hits on enemies count (no chain hits / damage over time).

require "/re/traits/shield.lua"

reTraits.define("hit_shield", {
  init = function(self, w)
    self.state.readyAt = 0
  end,

  hitDealt = function(self, w, hit, atk)
    if hit.noProc or hit.targetType == "other" then return end
    if hit.damage <= 0 and not hit.killed then return end
    if w.time < self.state.readyAt then return end
    self.state.readyAt = w.time + (self.config.cooldown or 1)
    reShield.grant(self.config.fraction or 0.02, self.config.cap or 0.2)
  end
})
