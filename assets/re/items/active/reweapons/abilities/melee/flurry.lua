-- Flurry ("charged"), adapted from the vanilla spear alt ability of the same name.
-- Vanilla keeps stabbing while the button is held; here a full charge releases a fixed
-- number of rapid stabs that always play to the end (SPEC: held attacks become forced
-- sequences). Every stab is its own hit group; the damage of the charged attack is split
-- evenly between them, the last one carries the knockback. Between two stabs the spear
-- pulls back and follows the cursor again, so the flurry can be walked onto a target.
--
-- config:
--   charge : { time, ... }                 (handled by the core)
--   cycleTime : seconds of the release sequence = stabs * swing + (stabs - 1) * gap + recover
--   stabs = 6, hitSlots = stabs, gap = 0.05 (seconds between two stabs)
--   knockback = 4, finalKnockback = 35
--   cycleRotationOffsets = [0, 7.5, -7.5]   degrees added to arm and weapon, cycled per stab
--   swoosh = "fire", sound = "flurry", damageKind
--   stances : { charge, charged, ready (allowRotate), swing, recover }

require "/items/active/reweapons/reability.lua"

local Flurry = ReAbility.define("flurry", {})

function Flurry:init()
  local c = self.config
  self.stabs = math.max(1, c.stabs or 6)
  self.swings = {}
  local swing = self:stance("swing") or {}
  local offsets = c.cycleRotationOffsets or { 0 }
  for i = 1, self.stabs do
    local off = offsets[(i - 1) % #offsets + 1] or 0
    self.swings[i] = setmetatable({
      armRotation = (swing.armRotation or 0) + off,
      weaponRotation = (swing.weaponRotation or 0) + off
    }, { __index = swing })
  end
end

function Flurry:attackInfo()
  return { cycleTime = self.config.cycleTime or 0.95, hitSlots = self.config.hitSlots or self.stabs }
end

function Flurry:run(atk)
  local w = self.weapon
  local c = self.config
  local damage = self:damage(1 / self.stabs)
  local gap = c.gap or 0.05

  for i = 1, self.stabs do
    local swing = self.swings[i]
    self:setStance(swing)
    w:updateAim()
    self:setAnimationState("swoosh", c.swoosh or "fire", true)
    self:playSound(c.sound or "flurry")
    self:burstParticles(atk.element .. "swoosh")

    local last = i == self.stabs
    local opts = {
      damage = damage,
      knockback = last and (c.finalKnockback or 35) or (c.knockback or 4),
      knockbackMode = "aim",
      kind = c.damageKind,
      group = "stab" .. i
    }
    self:wait(swing.duration or 0.1, function()
      self:melee(w:partArea(c.swooshPart or "swoosh"), opts)
    end)

    if not last then
      self:setStance("ready")
      self:wait(gap)
    end
  end

  local recover = self:setStance("recover", 0.08) or {}
  self:wait(recover.duration or 0.15)
end
