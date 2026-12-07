-- sbtest_cookweaponprobe status effect:
--   sbtestCookWeapon.set(totals, stats) -> true   cookTotals = totals; stats = { reFood_x = value } (value modifiers)
--   sbtestCookWeapon.get(names)         -> { totals, stats = { name = value } }
-- The held re-weapon's cook_food trait picks the change up within 0.25 s.

function init()
  self.group = nil
  message.setHandler("sbtestCookWeapon.set", function(_, _, totals, stats)
    status.setStatusProperty("cookTotals", totals or {})
    if self.group then effect.removeStatModifierGroup(self.group) self.group = nil end
    local mods = {}
    for name, value in pairs(stats or {}) do mods[#mods + 1] = { stat = name, amount = value } end
    if #mods > 0 then self.group = effect.addStatModifierGroup(mods) end
    return true
  end)
  message.setHandler("sbtestCookWeapon.get", function(_, _, names)
    local values = {}
    for _, name in ipairs(names or {}) do values[name] = status.stat(name) end
    return { totals = status.statusProperty("cookTotals"), stats = values }
  end)
end

function update(dt) end

function uninit() end
