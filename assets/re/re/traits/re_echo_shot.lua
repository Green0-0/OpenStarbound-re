-- Echo Shot: every projectile is fired a second time after config.delay seconds from the
-- SAME position and direction (both are frozen in the spec when fire() runs, so it does not
-- matter where the holder is by then). All projectiles deal config.damageMultiplier damage.
-- Weapon script context.

require "/re/traits/re_multishot.lua"

reTraits.define("re_echo_shot", {
  expandProjectiles = function(self, w, specs, atk)
    local c = self.config
    local mult = c.damageMultiplier or 0.6
    local n = #specs
    local any = false
    for i = 1, n do
      local s = specs[i]
      if not s.noDuplicate then
        s.damage = (s.damage or 0) * mult
        local e = reProjectiles.copySpec(s)
        e.position = { s.position[1], s.position[2] }
        e.aimVector = { s.aimVector[1], s.aimVector[2] }
        e.delay = (s.delay or 0) + (c.delay or 0.2)
        e.echo = true
        specs[#specs + 1] = e
        any = true
      end
    end
    if any then reMultishot.split(atk, self.id, 2) end
  end,

  ammoDrop = function(self, w, info)
    reMultishot.ammoDrop(w, info)
  end
})
