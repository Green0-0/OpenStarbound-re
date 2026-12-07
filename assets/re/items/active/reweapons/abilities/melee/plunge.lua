-- Plunge ("charged"), adapted from the vanilla broadsword alt ability Pogo Sword
-- (downstab). Vanilla holds the blade down for as long as the button is held; here a full
-- charge releases one fixed sequence: leap (on the ground) or a short hang (after an air
-- charge), a fast dive with the blade pointing down, and a shock ring where it lands.
--
--   dive   : a hitbox under the holder while falling (share diveShare of the damage)
--   impact : projectile re_plungeimpact at the feet, 3.5 blocks to both sides (the rest;
--            the whole charged damage when the dive hit nothing, so a plunge next to an
--            enemy is not worth half a plunge onto it)
--
-- The dive speed stays below the 40 blocks/s at which the player's fall damage starts
-- counting, so the plunge itself never hurts. The holder can still steer sideways.
--
-- config:
--   charge : { time, ... }                 (handled by the core)
--   cycleTime : seconds of the release sequence (leap + dive + landing), hitSlots = 2
--   leapSpeed = 30 (blocks/s up, from the ground), leapTime = 0.3 (max seconds of rising)
--   hangTime = 0.08 (air release), diveSpeed = 38, maxDiveTime = 0.9
--   diveShare = 0.5, diveArea (owner space poly under the holder), diveKnockback
--   impactProjectile = "re_plungeimpact", impactKnockback, feetOffset (default: bound box)
--   sounds: "leap", "plunge"
--   stances : { charge, charged, leap, stab, land }

require "/items/active/reweapons/reability.lua"

local Plunge = ReAbility.define("plunge", {})

local DIVE_AREA = { {-0.9, -0.75}, {0.9, -0.75}, {0.6, -4.25}, {-0.6, -4.25} }

function Plunge:attackInfo()
  return { cycleTime = self.config.cycleTime or 0.6, hitSlots = self.config.hitSlots or 2 }
end

local function feetOffset(c)
  if c.feetOffset then return c.feetOffset end
  local ok, box = pcall(mcontroller.boundBox)
  if ok and type(box) == "table" and box[2] then return box[2] end
  return -2.5
end

function Plunge:run(atk)
  local w = self.weapon
  local c = self.config
  local diveShare = c.diveShare or 0.5

  -- the dive moves the holder: give up the air freeze of an air charge
  w:setAirFreeze(false)
  self:setStance("leap", 0.05)
  if mcontroller.onGround() then
    self:playSound("leap")
    mcontroller.setYVelocity(c.leapSpeed or 30)
    local apex = c.apexSpeed or 5
    self:waitUntil(function(elapsed)
      mcontroller.controlModifiers({ jumpingSuppressed = true })
      return elapsed > 0.03 and mcontroller.yVelocity() <= apex
    end, c.leapTime or 0.3)
  else
    self:wait(c.hangTime or 0.08, function()
      mcontroller.controlModifiers({ jumpingSuppressed = true })
      mcontroller.setYVelocity(0)
    end)
  end

  self:setStance("stab")
  w:updateAim()
  self:playSound("plunge")
  local diveOpts = {
    damage = self:damage(diveShare),
    knockback = c.diveKnockback or 12,
    knockbackMode = "facing",
    kind = c.damageKind,
    ownerSpace = true,
    group = "dive"
  }
  local area = c.diveArea or DIVE_AREA
  local speed = c.diveSpeed or 38
  local landed = self:waitUntil(function()
    if mcontroller.onGround() then return true end
    mcontroller.controlModifiers({ jumpingSuppressed = true })
    mcontroller.setYVelocity(-speed)
    self:melee(area, diveOpts)
    return false
  end, c.maxDiveTime or 0.9)

  if landed then
    local pos = mcontroller.position()
    mcontroller.setVelocity({ 0, 0 })
    self:fire({
      type = c.impactProjectile or "re_plungeimpact",
      position = { pos[1], pos[2] + feetOffset(c) + 1.0 },
      aimVector = { w.aimDirection, 0 },
      damage = self:damage(atk.hits > 0 and (1 - diveShare) or 1),
      knockback = c.impactKnockback
    })
  end

  local land = self:setStance("land", 0.05) or {}
  self:wait(land.duration or 0.2, function()
    if landed then w:lockMovement() end
  end)
end
