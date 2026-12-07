-- Ricochet Mark (pistol "secondary"): spends energy (no ammo) on a tagging dart. The first
-- enemy it hits is MARKED: for `duration` seconds, every primary shot of this gun that hits
-- the marked enemy ricochets to the nearest other enemy in sight for `damageFactor` of the
-- damage that shot dealt, up to `ricochets` times. Marking another enemy keeps the old mark.
-- A missed dart is wasted energy; with a single enemy around the mark does nothing: it is
-- a crowd tool that rewards landing every shot on one target, not a damage button.
--
-- Mechanics: the dart carries sourceData.tag "re_mark" and an onHit statusEffect entry
-- (target side: the outline of /stats/effects/re/re_ricochetmark). When its hit comes back
-- the weapon remembers the target (weapon side, lost when the gun is put away). Ricochets
-- are noProc projectiles spawned at the hit position: no energy, no ammo, no chains. The
-- marked enemy ignores its own ricochet (sourceData.exclude) but the projectile still
-- touches it first, so ricochetProjectile needs pierceCount 1 to get past it.
--
-- config: energyCost, baseDamage (flat, dart), duration, ricochets, range, damageFactor,
--         projectile (dart spec), ricochetProjectile (spec), markEffect, muzzle, stances { fire, cooldown }
-- Draw data "ricochetmark": { seq, marks = { { id, time, charges }, ... } } (reticles).

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/gun/gunkit.lua"

local Mark = ReAbility.define("ricochetmark", {})

function Mark:init()
  self.marks = {}        -- targetId -> { expires (weapon time), charges }
  self.markCount = 0
  self.seq = 0
end

function Mark:duration()
  return (self.config.duration or 8) * self:stat("secondaryPower")
end

function Mark:pushDraw()
  local w = self.weapon
  local list = {}
  for id, m in pairs(self.marks) do
    list[#list + 1] = { id = id, time = m.expires - w.time, charges = m.charges }
  end
  self.markCount = #list
  self.seq = self.seq + 1
  w:setDrawData("ricochetmark", #list > 0 and { seq = self.seq, marks = list } or nil)
end

function Mark:update(dt)
  local w = self.weapon
  reGun.tick(w)
  if self.markCount == 0 then return end
  local changed = false
  for id, m in pairs(self.marks) do
    if w.time >= m.expires or m.charges <= 0 or not world.entityExists(id) then
      self.marks[id] = nil
      changed = true
    end
  end
  if changed then self:pushDraw() end
end

function Mark:attackInfo()
  return { cycleTime = self.config.cycleTime or 0.3, hitSlots = 1 }
end

function Mark:run(atk)
  local c = self.config
  self.markAttack = atk
  local spec = re.copy(c.projectile or { type = "re_gunmarkdart" })
  spec.damage = self:flatDamage(c.baseDamage or 2)
  spec.sourceData = {
    tag = "re_mark",
    onHit = { { type = "statusEffect", effect = c.markEffect or "re_ricochetmark", duration = self:duration() } }
  }
  self:fire(spec)
  reGun.muzzleFlash(self, c.muzzle or { sound = "markFire", smoke = false })
  reGun.recoil(self, 0)
  self:waitReal(0.1)
  self:setCancelable(true)
  self:waitReal((c.cycleTime or 0.3) - 0.1)
end

-- Hook: the dart landed (mark the target) or a primary shot hit a marked target (ricochet).
function Mark:hitDealt(w, hit, atk)
  local c = self.config
  if hit.tag == "re_mark" then
    if not hit.killed then
      self.marks[hit.targetId] = { expires = w.time + self:duration(), charges = c.ricochets or 6 }
      self:pushDraw()
      self:playSound("markHit")
    end
    return
  end
  if hit.noProc or atk.slot ~= "primary" then return end
  local m = self.marks[hit.targetId]
  if not m or m.charges <= 0 or w.time >= m.expires then return end
  if not hit.position then return end

  local nextId = re.nearestEnemy(w.ownerId, hit.position, c.range or 18, { lineOfSight = true, exclude = hit.targetId })
  if nextId then
    local to = world.distance(world.entityPosition(nextId), hit.position)
    local spec = re.copy(c.ricochetProjectile or { type = "re_gunricochet", pierceCount = 1 })
    spec.position = hit.position
    spec.aimVector = re.vnorm(to)
    spec.damage = hit.damage / math.max(0.01, activeItem.ownerPowerMultiplier()) * (c.damageFactor or 0.75)
    spec.atk = self.markAttack
    spec.applyStats = false
    spec.noHooks = true
    spec.sourceData = { noProc = true, tag = "re_ricochet", exclude = hit.targetId }
    reProjectiles.fire(w, spec)
    m.charges = m.charges - 1
    self:playSound("ricochet")
  end
  if hit.killed or m.charges <= 0 then self.marks[hit.targetId] = nil end
  self:pushDraw()
end

function Mark:uninit()
  self.weapon:setDrawData("ricochetmark", nil)
end
