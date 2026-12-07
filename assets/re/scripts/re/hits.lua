-- re-combat SOURCE side hit tracking. Reads the holder's status.inflictedDamageSince /
-- status.damageTakenSince and turns notifications into `hit` records for the weapon.
-- Used by reweapon.lua; see doc/combat/framework.md ("Hits").

require "/scripts/re/util.lua"

reHits = reHits or {}

local Tracker = {}
Tracker.__index = Tracker

-- weaponUid: only inflicted notifications whose sourceData.weapon matches are reported.
function reHits.newTracker(weaponUid)
  local t = setmetatable({ uid = weaponUid }, Tracker)
  -- start at "now" so damage dealt before the weapon was drawn is not replayed
  local _, inflictedStep = status.inflictedDamageSince()
  local _, takenStep = status.damageTakenSince()
  t.inflictedStep = inflictedStep
  t.takenStep = takenStep
  return t
end

-- Converts an inflicted damage notification into a hit record, or nil when it is not ours.
function reHits.toHit(n, weaponUid)
  local sd = n.sourceData
  if type(sd) ~= "table" or sd.re ~= true or sd.weapon ~= weaponUid then return nil end
  local hitType = type(n.hitType) == "string" and string.lower(n.hitType) or ""
  return {
    targetId = n.targetEntityId,
    position = n.position,
    damage = n.damageDealt or 0,
    healthLost = n.healthLost or 0,
    killed = n.killed == true or hitType == "kill",
    negated = n.negated == true,
    targetType = n.targetType or re.targetType(n.targetEntityId),
    boss = n.boss == true,
    healthBefore = n.targetHealthBefore,
    maxHealth = n.targetMaxHealth,
    multiplier = n.targetMultiplier or 1,
    attackId = sd.attack,
    kind = sd.kind,
    slot = sd.slot,
    ability = sd.ability,
    element = sd.element,
    noProc = sd.noProc == true,
    dot = sd.dot == true,
    tag = sd.tag,
    damageSourceKind = n.damageSourceKind,
    notification = n
  }
end

-- Calls onHit(hit) for every new notification caused by this weapon.
function Tracker:pollInflicted(onHit)
  local notifications, step = status.inflictedDamageSince(self.inflictedStep)
  self.inflictedStep = step
  for i = 1, #notifications do
    local hit = reHits.toHit(notifications[i], self.uid)
    if hit then onHit(hit) end
  end
end

-- Calls onTaken(notification, negated) for every new damage notification the holder received.
function Tracker:pollTaken(onTaken)
  local notifications, step = status.damageTakenSince(self.takenStep)
  self.takenStep = step
  for i = 1, #notifications do
    local n = notifications[i]
    onTaken(n, n.negated == true)
  end
end
