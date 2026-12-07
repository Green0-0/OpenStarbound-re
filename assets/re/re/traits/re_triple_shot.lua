-- Triple Shot: every projectile becomes config.count projectiles in a shotgun arc
-- (config.arcStep radians apart, centred on the original direction), each dealing
-- config.damageMultiplier of the damage. Weapon script context.

require "/re/traits/re_multishot.lua"

reTraits.define("re_triple_shot", {
  expandProjectiles = function(self, w, specs, atk)
    local c = self.config
    local count = c.count or 3
    local step = c.arcStep or 0.12
    local mult = c.damageMultiplier or 0.5
    local n = #specs
    local out = {}
    local any = false
    for i = 1, n do
      local s = specs[i]
      if s.noDuplicate then
        out[#out + 1] = s
      else
        any = true
        s.damage = (s.damage or 0) * mult
        local base = s.aimVector
        for k = 1, count do
          local p = k == 1 and s or reProjectiles.copySpec(s)
          p.aimVector = re.vrotate(base, step * (k - 1 - (count - 1) / 2))
          p.arcIndex = k
          out[#out + 1] = p
        end
      end
    end
    -- the list is the pipeline's own table: rewrite it in place
    for i = 1, #out do specs[i] = out[i] end
    for i = #out + 1, #specs do specs[i] = nil end
    if any then reMultishot.split(atk, self.id, count) end
  end,

  ammoDrop = function(self, w, info)
    reMultishot.ammoDrop(w, info)
  end
})
