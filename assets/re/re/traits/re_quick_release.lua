-- Quick Release: the charged attack fires on ANY release. Not fully charged it deals
-- damage proportional to the charge progress, never less than config.minimum (20%), so
-- there is no dead zone where a release does nothing. A full charge is unchanged.
-- The energy budget of a partial release is scaled to the time actually spent (release
-- sequence + the part of the charge that was held), so spamming short charges does not
-- gain energy faster than ~5/s. Primary damage +30% is a declarative stat.
-- Weapon script context.

reTraits.define("re_quick_release", {
  chargeRelease = function(self, w, c)
    if c.full then return end
    local p = math.max(self.config.minimum or 0.2, c.progress or 0)
    c.allow = true
    c.damageMultiplier = (c.damageMultiplier or 1) * p
    c.partial = p
  end,

  attackStart = function(self, w, atk)
    local c = atk.charge
    if atk.kind ~= "charged" or not c or not c.partial or atk.cycleTime <= 0 then return end
    local base = c.baseDuration or 0
    local release = math.max(0, atk.cycleTime - base)
    atk.energyMultiplier = atk.energyMultiplier * (release + (c.progress or 0) * base) / atk.cycleTime
  end
})
