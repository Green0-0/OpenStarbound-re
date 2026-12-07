-- Spell Cast: the "charged" ability of the test staves (Icicle Wave, Flare Bomb, Hurricane,
-- Tendril Shot). The core does the charging (hold, cannot move, hit interrupts, air freeze);
-- this is the release: the staff snaps forward and the configured projectile(s) leave its
-- tip in the aim direction through the projectile pipeline. What the spell IS lives in the
-- projectile config (behaviours, pierce, tick damage, explosion ...), not here.
--
-- config:
--   charge      { time, sound, fullSound, loopSound, particleEmitter, animationStates ... }  (core)
--   cycleTime   seconds of the release sequence (= cast + recover stance durations), hitSlots
--   projectile  reProjectiles.fire spec without damage: { type, count, spread, speed, ... }
--   damageShare share of the cast damage PER PROJECTILE (default 1 / count)
--   castSound, castEmitter (burst particle emitter)
--   glowLight   name of an animation light that follows the charge (default "glow"),
--   glowColor   {r, g, b} at full charge, glowIdle fraction of it while not charging (0.3)
--   stances     { charge, charged, cast, recover }
--
-- It also corrects the fire origin: muzzleOffset is the staff's orb in item space, but the
-- stances rotate the staff in the hand (weaponRotation), which activeItem.handPosition does
-- not know. Without this the spell would leave from where the orb is NOT drawn.

require "/scripts/vec2.lua"
require "/items/active/reweapons/reability.lua"

local SpellCast = ReAbility.define("spellcast", {})

function SpellCast:init()
  self.glowLevel = nil
  self:setGlow(0)
end

-- level 0..1 -> light colour between glowIdle * glowColor and glowColor (8 steps: the
-- animator light is networked, so it is only written when the step changes).
function SpellCast:setGlow(level)
  local c = self.config
  if not c.glowColor then return end
  local step = math.floor(re.clamp(level, 0, 1) * 8 + 0.5)
  if step == self.glowLevel then return end
  self.glowLevel = step
  local idle = c.glowIdle or 0.3
  local k = idle + (1 - idle) * step / 8
  local color = { math.floor(c.glowColor[1] * k), math.floor(c.glowColor[2] * k), math.floor(c.glowColor[3] * k) }
  pcall(animator.setLightColor, c.glowLight or "glow", color)
end

-- ------------------------------------------------------------------ hooks

function SpellCast:chargeUpdate(w, c, dt)
  self:setGlow(c.progress)
end

function SpellCast:chargeEnd(w, c, reason)
  if reason ~= "release" then self:setGlow(0) end
end

-- Fire origin at the orb of the staff as it is drawn. Leaves the origin alone when a trait
-- has already moved it (flying weapon, halo, autonomous staff) or the weapon is not held.
function SpellCast:fireOrigin(w, o)
  if w.held == false then return end
  local rotation = w.weaponRotation or 0
  if rotation == 0 then return end
  local default = vec2.add(o.ownerPosition, activeItem.handPosition(w.muzzleOffset))
  if math.abs(default[1] - o.position[1]) > 0.01 or math.abs(default[2] - o.position[2]) > 0.01 then return end
  local center = w.weaponRotationCenter or {0, 0}
  local tip = vec2.add(vec2.rotate(vec2.sub(vec2.add(w.muzzleOffset, w.weaponOffset or {0, 0}), center), rotation), center)
  o.position = vec2.add(o.ownerPosition, activeItem.handPosition(tip))
end

-- ------------------------------------------------------------------ the release

function SpellCast:run(atk)
  local w, c = self.weapon, self.config

  -- snap (no blend): the pose decides where the projectile leaves from
  local cast = self:setStance("cast") or {}
  w:updateAim()
  self:setGlow(1)
  self:playSound(c.castSound or "cast")
  self:burstParticles(c.castEmitter)

  local spec = re.copy(c.projectile or {})
  spec.damage = self:damage(c.damageShare or (1 / (spec.count or 1)))
  local origin = w:fireOrigin()
  if origin.blocked then
    -- orb inside terrain (casting against a wall): leave from the caster instead of from inside the wall
    spec.position = { origin.ownerPosition[1], origin.ownerPosition[2] }
  end
  self:fire(spec)

  self:wait(cast.duration or 0.18, function(k) self:setGlow(1 - k) end)
  local recover = self:setStance("recover", 0.12) or {}
  self:setCancelable(true)                      -- the tail may be cut by the next charge or the secondary
  self:wait(recover.duration or 0.2)
end

function SpellCast:interrupt(reason)
  self:setGlow(0)
end
