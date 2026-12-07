-- Thunder Slam ("charged"), adapted from the vanilla hammer alt ability Energy Wave
-- (shockwave). Vanilla charges it with energy while the button is held; here the core's
-- charge replaces that and the release is one forced sequence:
--
--   (in the air: the holder drops straight down first, so an air charge ends in a slam)
--   windup -> slam: a melee hit around the hammer head (share slamShare of the damage)
--          -> a wave of pillars runs along the ground in both directions (the rest).
--
-- The pillars are projectiles spawned through the pipeline with an increasing delay; they
-- share one damageRepeatGroup, so the whole wave hits each enemy exactly once. The wave
-- follows steps of one block up or down and stops at walls and gaps, like vanilla.
--
-- config:
--   charge : { time, ... }                 (handled by the core)
--   cycleTime : seconds of the release sequence, hitSlots = 2 (slam + wave)
--   slamShare = 0.5, knockback (slam), waveKnockback
--   projectile = "re_meleeshockwave", maxDistance = 10 (blocks per side), waveDelay = 0.03
--   (seconds per block), bothDirections = true
--   impactLine = [[1.25, -1.5], [1.25, -4.5]] : owner-space line (facing right) scanned for
--   the ground under the hammer head; shockwaveHeight, shockwaveBounds : pillar placement
--   diveSpeed = 36, maxDiveTime = 0.6 (air release)
--   swoosh = "fire", sounds: "slam", "impact"; damageKind
--   stances : { charge, charged, dive, windup, fire, recover }

require "/items/active/reweapons/reability.lua"

local Shockwave = ReAbility.define("shockwave", {})

local GROUND = { "Null", "Block", "Dynamic", "Slippery" }

function Shockwave:attackInfo()
  return { cycleTime = self.config.cycleTime or 0.7, hitSlots = self.config.hitSlots or 2 }
end

-- Centre of the first solid block under the hammer head, or nil.
function Shockwave:impactPosition()
  local c = self.config
  local line = c.impactLine or { {1.25, -1.5}, {1.25, -4.5} }
  local dir = self.weapon.aimDirection
  local pos = mcontroller.position()
  local a = { pos[1] + line[1][1] * dir, pos[2] + line[1][2] }
  local b = { pos[1] + line[2][1] * dir, pos[2] + line[2][2] }
  local blocks = world.collisionBlocksAlongLine(a, b, { "Null", "Block" })
  if blocks and #blocks > 0 then
    return { blocks[1][1] + 0.5, blocks[1][2] + 0.5 }
  end
  return nil
end

-- Pillar positions along the ground: { { position, distance, direction }, ... }
function Shockwave:wavePositions(impact)
  local c = self.config
  local height = c.shockwaveHeight or 1.375
  local bounds = c.shockwaveBounds or { -0.4, -1.375, 0.4, 0.0 }
  local maxDistance = c.maxDistance or 10
  local out = {}
  local directions = c.bothDirections == false and { 1 } or { 1, -1 }
  for _, d in ipairs(directions) do
    local dir = d * self.weapon.aimDirection
    local y = impact[2]
    -- the pillar under the hammer belongs to the forward direction only
    for i = (d == 1 and 0 or 1), maxDistance do
      local found = false
      for _, step in ipairs({ 0, -1, 1 }) do
        local x = impact[1] + dir * i
        local wave = { x, y + 0.5 + step + height }
        local rect = { wave[1] + bounds[1], wave[2] + bounds[2], wave[1] + bounds[3], wave[2] + bounds[4] }
        if world.pointTileCollision({ x, y + step }, GROUND) and not world.rectTileCollision(rect, GROUND) then
          out[#out + 1] = { position = wave, distance = i, direction = dir }
          y = y + step
          found = true
          break
        end
      end
      if not found then break end
    end
  end
  return out
end

function Shockwave:fireWave(atk)
  local w = self.weapon
  local c = self.config
  local impact = self:impactPosition()
  if not impact then return false end
  local positions = self:wavePositions(impact)
  if #positions == 0 then return false end

  local damage = self:damage(1 - (c.slamShare or 0.5))
  local group = w.uid .. ":" .. atk.id .. ":wave"
  local delay = c.waveDelay or 0.03
  for _, p in ipairs(positions) do
    self:fire({
      type = c.projectile or "re_meleeshockwave",
      position = p.position,
      aimVector = { p.direction, 0 },
      damage = damage,
      knockback = c.waveKnockback,
      delay = p.distance * delay,
      params = { damageRepeatGroup = group, damageRepeatTimeout = 5 }
    })
  end
  return true
end

function Shockwave:run(atk)
  local w = self.weapon
  local c = self.config

  if not mcontroller.onGround() then
    -- an air charge ends in a dive: the wave needs ground
    w:setAirFreeze(false)
    self:setStance("dive", 0.05)
    local speed = c.diveSpeed or 36
    self:waitUntil(function()
      if mcontroller.onGround() then return true end
      mcontroller.controlModifiers({ movementSuppressed = true, jumpingSuppressed = true })
      mcontroller.setVelocity({ 0, -speed })
      return false
    end, c.maxDiveTime or 0.6)
  end

  local function hold() w:lockMovement() end

  local windup = self:setStance("windup", 0.04) or {}
  self:wait(windup.duration or 0.08, hold)

  local fire = self:setStance("fire") or {}
  w:updateAim()
  self:setAnimationState("swoosh", c.swoosh or "fire", true)
  self:playSound(c.sound or "slam")
  self:burstParticles(atk.element .. "swoosh")

  local opts = {
    damage = self:damage(c.slamShare or 0.5),
    knockback = c.knockback or 40,
    knockbackMode = "facing",
    kind = c.damageKind,
    group = "slam"
  }
  if self:fireWave(atk) then
    self:playSound("impact")
    self:burstParticles("groundImpact")
  end

  self:wait(fire.duration or 0.3, function()
    hold()
    self:melee(w:partArea(c.swooshPart or "swoosh"), opts)
  end)

  local recover = self:setStance("recover", 0.1) or {}
  self:wait(recover.duration or 0.25, hold)
end
