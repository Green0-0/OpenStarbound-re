-- Spin Slash ("charged"), adapted from the vanilla broadsword alt ability of the same name.
-- Vanilla spins for as long as the button is held; here a full charge releases a fixed
-- number of rotations that always play to the end (SPEC: held attacks become forced
-- sequences).
--
-- One rotation = two slashes: one on the facing side, then the holder turns around and
-- cuts on the other side. The live hitbox is always the swoosh that is on screen. Both
-- slashes of a rotation share one hit group, so a rotation hits every enemy around the
-- holder exactly once, whichever side it stands on, and the damage of the charged attack
-- is split evenly between the rotations. The last rotation carries the knockback.
-- The holder may walk (not run) while spinning; after an air charge the spin hangs in
-- the air (the core's air freeze stays on).
--
-- config:
--   charge : { time, ... }                 (handled by the core)
--   cycleTime : seconds of the release sequence = 2 * rotations * (windup + slash) + recover
--   rotations = 2, hitSlots = rotations
--   knockback = 6, finalKnockback = 30
--   swooshState = "spinSwoosh" (state type and part name), sound = "spin", damageKind
--   armRotationOffsets = [20, -20, 0, 0]   degrees added to the windup, cycled per slash
--   stances : { charge, charged, windup, slash, recover }

require "/items/active/reweapons/reability.lua"

local SpinSlash = ReAbility.define("spinslash", {})

local function offsetStance(stance, degrees)
  if not stance or degrees == 0 then return stance end
  return setmetatable({ armRotation = (stance.armRotation or 0) + degrees }, { __index = stance })
end

function SpinSlash:init()
  local c = self.config
  self.rotations = math.max(1, c.rotations or 2)
  self.windups = {}
  local offsets = c.armRotationOffsets or { 0 }
  for i = 1, self.rotations * 2 do
    self.windups[i] = offsetStance(self:stance("windup"), offsets[(i - 1) % #offsets + 1] or 0)
  end
end

function SpinSlash:attackInfo()
  return { cycleTime = self.config.cycleTime or 0.8, hitSlots = self.config.hitSlots or self.rotations }
end

function SpinSlash:run(atk)
  local w = self.weapon
  local c = self.config
  local part = c.swooshState or "spinSwoosh"
  local slash = self:stance("slash") or {}
  local damage = self:damage(1 / self.rotations)
  local startDirection = w.aimDirection

  local function walkOnly()
    if not w.airFrozen then mcontroller.controlModifiers({ runningSuppressed = true }) end
  end

  for rotation = 1, self.rotations do
    local last = rotation == self.rotations
    local opts = {
      damage = damage,
      knockback = last and (c.finalKnockback or 30) or (c.knockback or 6),
      knockbackMode = "facing",
      kind = c.damageKind,
      group = "spin" .. rotation
    }
    for side = 1, 2 do
      -- front first, then turn around (the stances do not follow the cursor)
      w.aimDirection = side == 1 and startDirection or -startDirection
      local windup = self.windups[(rotation - 1) * 2 + side] or {}
      self:setStance(windup)
      w:updateAim()
      self:wait(windup.duration or 0.058, walkOnly)

      self:setStance(slash)
      w:updateAim()
      self:setAnimationState(part, "fire", true)
      self:playSound(c.sound or "spin")
      self:burstParticles(atk.element .. "swoosh")
      self:wait(slash.duration or 0.092, function()
        walkOnly()
        self:melee(w:partArea(part), opts)
      end)
    end
  end

  w.aimDirection = startDirection
  local recover = self:setStance("recover", 0.08) or {}
  self:wait(recover.duration or 0.125)
end
