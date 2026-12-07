-- Spin Jump ("secondary", built from scratch): a spinning slash that launches the holder
-- upward. Works on the ground and in mid-air (every use costs energy, nothing else limits
-- it), keeps the horizontal momentum and leaves the holder free to steer: a mobility tool
-- that also cuts whatever is around.
--
-- Movement model (doc/combat/movement.md): the launch is a plain mcontroller.setYVelocity,
-- not controlJump (which adds the jump speed to the current velocity and is subject to the
-- variable-jump release cut). Before the launch the vertical velocity is held at 0 for
-- `hangTime`: a readable anticipation frame, the same launch height whether the holder was
-- rising or falling, and it clears the engine's "ascending from a jump" flag, so letting
-- go of the jump key during the spin cannot cut the launch short.
--
-- config:
--   energyCost
--   jumpSpeed = 40 : launch speed in blocks/s (40 = about 6.7 blocks; height goes with
--                    its square, so secondaryPower scales the speed by its square root)
--   hangTime = 0.05
--   rotations = 2 : one rotation = a slash on each side sharing one hit group, so a
--                   rotation hits every enemy around the holder once
--   baseDamage : flat level-1 damage of EACH rotation
--   knockback, swooshState = "spinSwoosh", sound = "spinjump", damageKind
--   stances : { windup, spinWindup, slash, recover }

require "/items/active/reweapons/reability.lua"

local SpinJump = ReAbility.define("spinjump", {})

function SpinJump:run(atk)
  local w = self.weapon
  local c = self.config
  local part = c.swooshState or "spinSwoosh"
  local rotations = math.max(1, c.rotations or 2)
  local startDirection = w.aimDirection

  self:setStance("windup", 0.03)
  self:waitReal(c.hangTime or 0.05, function()
    mcontroller.setYVelocity(0)
  end)

  mcontroller.setYVelocity((c.jumpSpeed or 40) * math.sqrt(self:stat("secondaryPower")))
  self:playSound(c.sound or "spinjump")

  local damage = self:flatDamage(c.baseDamage or 6)
  local spinWindup = self:stance("spinWindup") or {}
  local slash = self:stance("slash") or {}
  for rotation = 1, rotations do
    local opts = {
      damage = damage,
      knockback = c.knockback or 10,
      knockbackMode = "up",
      kind = c.damageKind,
      group = "spin" .. rotation
    }
    for side = 1, 2 do
      w.aimDirection = side == 1 and startDirection or -startDirection
      self:setStance(spinWindup)
      w:updateAim()
      self:waitReal(spinWindup.duration or 0.04)

      self:setStance(slash)
      w:updateAim()
      self:setAnimationState(part, "fire", true)
      self:waitReal(slash.duration or 0.07, function()
        self:melee(w:partArea(part), opts)
      end)
    end
  end

  w.aimDirection = startDirection
  local recover = self:setStance("recover", 0.08) or {}
  self:setCancelable(true)
  self:waitReal(recover.duration or 0.12)
end
