-- cook: uti_mech (buffs.md 8, "Mech damage and defense +%"). The modular mech vehicle's "script" is
-- patched to this file, which loads the original (/vehicles/modularmech/modularmech.lua, vanilla or FU)
-- in the same context and wraps it. b = driver's cookTotals.uti_mech / 100, read every 0.5 s through
-- world.entity(driverId):statusProperty (OpenStarbound):
--  * damage taken: applyDamage requests x 1/(1+b) (same "defense" convention as core_defense)
--  * damage dealt: every projectile the mech (its arms) spawns gets power x (1+b). Beam / melee arms that
--    use damage sources instead of projectiles are not covered.
require "/vehicles/modularmech/modularmech.lua"

local cookMech = { bonus = 0, timer = 0 }
local cookMechPrevUpdate = update
local cookMechPrevApplyDamage = applyDamage

local function driverBonus()
  local id = self and self.driverId
  if not id or type(world.entity) ~= "function" then return 0 end
  local ok, v = pcall(function()
    local t = world.entity(id):statusProperty("cookTotals")
    return type(t) == "table" and t.uti_mech or 0
  end)
  if not ok or type(v) ~= "number" then return 0 end
  return math.max(-0.9, v / 100)
end

function update(dt, ...)
  cookMech.timer = cookMech.timer - (dt or 0)
  if cookMech.timer <= 0 then
    cookMech.timer = 0.5
    cookMech.bonus = driverBonus()
  end
  if cookMechPrevUpdate then return cookMechPrevUpdate(dt, ...) end
end

if cookMechPrevApplyDamage then
  function applyDamage(damageRequest, ...)
    if cookMech.bonus ~= 0 and type(damageRequest) == "table" and type(damageRequest.damage) == "number" then
      damageRequest.damage = damageRequest.damage / (1 + cookMech.bonus)
    end
    return cookMechPrevApplyDamage(damageRequest, ...)
  end
end

local cookMechSpawnProjectile = world.spawnProjectile
world.spawnProjectile = function(ptype, pos, source, dir, track, params, ...)
  if cookMech.bonus ~= 0 and type(params) == "table" and type(params.power) == "number" then
    params.power = params.power * (1 + cookMech.bonus)
  end
  return cookMechSpawnProjectile(ptype, pos, source, dir, track, params, ...)
end
