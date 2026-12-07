-- Trait light: attacking and all projectiles emit light.
-- Weapon context. Projectiles: spec.lightColor (the pipeline turns it into a per-tick light
-- of the projectile on every client). Holder: a light while the weapon is not idle (press,
-- charge, attack, ability, recovery), drawn by light.draw.lua.

reTraits.define("light", {
  init = function(self, w)
    self.state.on = false
  end,

  stateChanged = function(self, w, old, new)
    local on = new ~= "idle"
    if on ~= self.state.on then
      self.state.on = on
      w:setDrawData(self.id, { on = on })
    end
  end,

  modifyProjectile = function(self, w, spec, atk)
    if spec.lightColor == nil then spec.lightColor = self.config.projectileLight or {150, 140, 105} end
  end,

  uninit = function(self, w)
    w:setDrawData(self.id, nil)
  end
})
