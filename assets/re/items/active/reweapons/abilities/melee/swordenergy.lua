-- Sword Energy ("secondary", built from scratch): a slash toward the cursor that throws a
-- crescent of blade energy. The crescent ignores terrain, passes through every enemy
-- (each is hit once) and flies very far: the sword's ranged complement.
--
-- The arm follows the cursor during the windup and the aim is frozen when the blade
-- comes down, so the swoosh and the crescent always point the same way.
--
-- config:
--   energyCost
--   baseDamage : flat level-1 damage of the crescent
--   projectile = "re_swordenergy", projectileSpeed, range (blocks; scaled by secondaryPower)
--   spawnDistance = 1.5 : blocks in front of the holder's centre where the crescent appears
--   knockback, swoosh = "fire", sound = "swordenergy"
--   stances : { windup (allowRotate), fire, recover }

require "/items/active/reweapons/reability.lua"

local SwordEnergy = ReAbility.define("swordenergy", {})

function SwordEnergy:run(atk)
  local w = self.weapon
  local c = self.config

  local windup = self:setStance("windup", 0.04) or {}
  self:waitReal(windup.duration or 0.08)

  -- freeze the aim of this tick for both the arm and the projectile
  local origin = w:fireOrigin()
  local aim = { origin.aimVector[1], origin.aimVector[2] }
  local fire = self:setStance("fire") or {}
  w:updateAim()
  self:setAnimationState("swoosh", c.swoosh or "fire", true)
  self:playSound(c.sound or "swordenergy")
  self:burstParticles(atk.element .. "swoosh")

  local projectileType = c.projectile or "re_swordenergy"
  local speed = c.projectileSpeed or reProjectiles.config(projectileType).speed or 75
  local range = (c.range or 90) * self:stat("secondaryPower")
  self:fire({
    type = projectileType,
    position = re.vadd(origin.ownerPosition, re.vmul(aim, c.spawnDistance or 1.5)),
    aimVector = aim,
    damage = self:flatDamage(c.baseDamage or 18),
    speed = speed,
    timeToLive = range / speed,
    knockback = c.knockback
  })

  self:waitReal(fire.duration or 0.14)

  local recover = self:setStance("recover", 0.08) or {}
  self:setCancelable(true)
  self:waitReal(recover.duration or 0.16)
  w.aimAngle = 0
end

-- The stances of this ability rotate the arm toward the cursor; the sword's other stances
-- do not, so the arm angle must not leak into them when this ability is cut short.
function SwordEnergy:interrupt(reason)
  self.weapon.aimAngle = 0
end
