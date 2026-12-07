-- Gun primary of the test guns ("basic" slot): one trigger pull = one use. Covers the
-- pistol (semi-auto: every click fires, clicks made during the cycle are buffered by the
-- core), the assault rifle ("auto": repeats while held, recoil bloom that recovers) and
-- the shotgun (pellets in a fan, close range damage bonus). Everything goes through
-- reProjectiles.fire, so projectile traits apply.
--
-- config (reWeapon.abilities.basic):
--   cycleTime      seconds between shots (damage per trigger pull = baseDps * cycleTime * damageShare)
--   auto           core: repeat while held
--   hitSlots       enemy hits of one pull that pay energy (pellet guns: > 1)
--   ammoPerShot    1
--   damageShare    1
--   projectile     reProjectiles.fire spec without damage ({ type, knockback, speed, sourceData, ... })
--   pellets        projectiles per pull (1); damage is split evenly
--   spread         total fan arc of the pellets (radians)
--   inaccuracy     base random deviation per projectile (radians)
--   bloom          { perShot, max, recovery (rad/s), delay (s before it recovers), kick (degrees of
--                  visible muzzle climb at full bloom) }: extra inaccuracy that builds while firing.
--                  Scaled by the weapon stat "gunBloom" (add stat: -0.5 = half the bloom).
--   cancelAfter    fraction of the cycle after which the secondary may cut in (0.35)
--   muzzle         reGun.muzzleFlash options ({ casing = true, pitch = {0.95, 1.05}, ... })
--   ammoReturn     how enemy hits turn into ammo pickups (see Fire:ammoDrop):
--                    { perHit = 1, bundle = 1, killBonus = 0 }     every hit banks perHit rounds; a
--                        pickup of `bundle` rounds drops when that many are banked (a kill
--                        flushes the bank + killBonus)
--                    { minHits = 3, amount = 1 }                   pellet guns: one pickup per pull,
--                        only when at least minHits pellets hit (or the pull killed)
--                  weapon side: reWeapon.ammoDrop.maxPerAttack must allow the hook to see the hits
--                  (pellet guns: = pellets).
--   reserve        { delay, interval, upTo }: the anti-softlock trickle. After `delay` seconds
--                  without firing, a gun below `upTo` rounds gets one round every `interval`.
--   stances        { fire, cooldown, dry }
--
-- Hooks it dispatches: "gunShot"(spec, atk) right before the shot is spawned (other
-- abilities / traits of the weapon may change the spec).

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/gun/gunkit.lua"

local Fire = ReAbility.define("gunfire", {})

function Fire:init()
  self.bloom = 0
  self.sinceShot = 100
  self.banked = 0
  self.reserveTimer = 0
  self.heldDry = false
end

function Fire:bloomScale()
  return math.max(0, 1 + self:stat("gunBloom"))
end

function Fire:update(dt)
  local w = self.weapon
  local c = self.config
  reGun.tick(w)
  self.sinceShot = self.sinceShot + dt

  local bloom = c.bloom
  if bloom and self.bloom > 0 and self.sinceShot >= (bloom.delay or 0.1) then
    self.bloom = math.max(0, self.bloom - (bloom.recovery or 0.3) * dt)
  end

  -- anti-softlock: an (almost) empty gun slowly finds a few rounds again
  local reserve = c.reserve
  if reserve and w.ammo < (reserve.upTo or 1) and self.sinceShot >= (reserve.delay or 3) then
    self.reserveTimer = self.reserveTimer + dt
    if self.reserveTimer >= (reserve.interval or 1) then
      self.reserveTimer = 0
      w:addAmmo(1, "reserve")
      self:playSound("reserve")
    end
  else
    self.reserveTimer = 0
  end
end

function Fire:canStart()
  local w = self.weapon
  local pressed = w.input.primaryPressed
  if reGun.locked(w) then
    if pressed then reGun.dryFire(self) end
    return false
  end
  if w.ammo + 1e-6 < (self.config.ammoPerShot or 1) then
    -- click on every press, and once when an automatic runs dry while the trigger is held
    if pressed or (w.input.primary and not self.heldDry) then
      self.heldDry = true
      reGun.dryFire(self)
    end
    return false
  end
  self.heldDry = false
  return not w:fireOrigin().blocked
end

function Fire:run(atk)
  local w = self.weapon
  local c = self.config
  if not w:consumeAmmo(c.ammoPerShot or 1) then return end
  -- did this shot start on the very tick the previous cycle allowed it?
  local continuous = self.nextShotTime ~= nil and math.abs(w.time - self.nextShotTime) < 1e-4

  local pellets = math.max(1, c.pellets or 1)
  local spec = re.copy(c.projectile or {})
  spec.count = pellets
  spec.spread = c.spread or 0
  spec.inaccuracy = (c.inaccuracy or 0) + self.bloom * self:bloomScale()
  spec.damage = self:damage((c.damageShare or 1) / pellets)
  w:hook("gunShot", spec, atk)
  self:fire(spec)

  local bloom = c.bloom
  local kick = 0
  if bloom then
    local scale = self:bloomScale()
    kick = (bloom.kick or 0) * (self.bloom / math.max(0.001, bloom.max or 0.1)) * scale * (0.6 + 0.4 * math.random())
    self.bloom = math.min(bloom.max or 0.1, self.bloom + (bloom.perShot or 0.01))
  end
  self.sinceShot = 0
  self.heldDry = false

  reGun.muzzleFlash(self, c.muzzle)
  reGun.recoil(self, kick)

  -- The cycle, timed so the NEXT shot can start exactly one cycle after this one: the
  -- coroutine ends one tick early (the core starts the next use on the following tick)
  -- and the sub-tick remainder is carried over while the fire is continuous. Without
  -- this a 0.11 s cycle would be rounded up to 8 ticks (7.5 instead of 9.1 rounds/s).
  local cycle = (c.cycleTime or 0.3) * (atk.timeScale or 1)
  local need = cycle - (continuous and self.carry or 0)
  local openAt = cycle * (c.cancelAfter or 0.35)
  local t = 0
  local dt = self.dt
  while t + dt < need - 1e-6 do
    if t >= openAt then self:setCancelable("secondary") end
    coroutine.yield()
    dt = self.dt
    t = t + dt
  end
  self.carry = math.max(0, math.min(dt, t + dt - need))
  self.nextShotTime = w.time + dt
end

-- Hook: decides what an enemy hit of this gun drops (framework.md section 12). Only the
-- core calls it, for primary, damaging, non-proc hits on enemies. Tile hits never get here.
function Fire:ammoDrop(w, info)
  local r = self.config.ammoReturn
  if not r then return end
  local atk, hit = info.atk, info.hit
  local killed = hit and hit.killed

  if r.minHits then
    local d = atk.data
    d.pelletHits = (d.pelletHits or 0) + 1
    if d.dropped or (d.pelletHits < r.minHits and not killed) then
      info.amount = 0
      return
    end
    d.dropped = true
    info.amount = r.amount or 1
    return
  end

  self.banked = self.banked + (r.perHit or 1) + (killed and (r.killBonus or 0) or 0)
  local bundle = r.bundle or 1
  if self.banked + 1e-6 < bundle and not killed then
    info.amount = 0
    return
  end
  local n = math.floor(self.banked + 1e-6)
  self.banked = self.banked - n
  info.amount = n
end
