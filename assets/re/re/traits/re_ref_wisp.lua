-- Weapon-side script of the reference trait re_ref_wisp (runs in the weapon's Lua context
-- on the holder's machine). Hooks are called as hook(self, w, ...): self is this trait's
-- instance ({ id, def, config, state, weapon }), w the ReWeapon context.

reTraits.define("re_ref_wisp", {
  init = function(self, w)
    self.state.count = 0
    self.state.strikes = 0
    self:publish(w)
  end,

  -- everything the draw handler needs travels through one scripted animation parameter
  publish = function(self, w)
    w:setDrawData(self.id, { count = self.state.count, of = self.config.hitsPerStrike, strikes = self.state.strikes })
  end,

  hitDealt = function(self, w, hit, atk)
    -- ignore our own strikes and other secondary hits (hit.noProc), and non-enemies
    if hit.noProc or hit.damage <= 0 or hit.targetType == "other" then return end
    self.state.count = self.state.count + 1
    if self.state.count >= self.config.hitsPerStrike then
      self.state.count = 0
      self.state.strikes = self.state.strikes + 1
      w:strike({
        position = hit.position,
        damage = hit.damage * self.config.damageFraction / activeItem.ownerPowerMultiplier(),
        radius = self.config.strikeRadius,
        element = "electric",
        kind = "electricplasma",
        tag = "wisp"
      })
    end
    self:publish(w)
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
  end
})
