-- Overcharge: holding a FULL charge longer adds damage proportional to the extra time:
-- +config.maxBonus (100%) once the extra time reaches config.capTime (1.0) x the charge
-- duration, i.e. at twice the charge time; nothing more beyond that. The energy budget
-- grows with the extra time that paid for damage, so the energy rate stays ~5/s.
-- The charge bar shows the overcharge (re_overcharge.draw.lua: second fill + flash at the
-- cap, driven by the core's reCharge parameter); the weapon replays its "charge full"
-- sound when the cap is reached. Primary damage +30% is a declarative stat.
-- Weapon script context.

reTraits.define("re_overcharge", {
  -- 0..1: how much of the overcharge window has been held
  fraction = function(self, c)
    local cap = (self.config.capTime or 1) * (c.duration or 1)
    if cap <= 0 then return 1 end
    return re.clamp((c.overTime or 0) / cap, 0, 1)
  end,

  chargeUpdate = function(self, w, c, dt)
    if c.full and not c.overMax and self:fraction(c) >= 1 then
      c.overMax = true
      w:playSound(c.config.fullSound or "chargeFull")
    end
  end,

  chargeRelease = function(self, w, c)
    if not c.full then return end
    local f = self:fraction(c)
    if f <= 0 then return end
    c.overcharge = f
    c.damageMultiplier = (c.damageMultiplier or 1) * (1 + (self.config.maxBonus or 1) * f)
  end,

  attackStart = function(self, w, atk)
    local c = atk.charge
    if atk.kind ~= "charged" or not c or not c.overcharge or atk.cycleTime <= 0 then return end
    local extra = c.overcharge * (self.config.capTime or 1) * (c.baseDuration or 0)
    atk.energyMultiplier = atk.energyMultiplier * (atk.cycleTime + extra) / atk.cycleTime
  end
})
