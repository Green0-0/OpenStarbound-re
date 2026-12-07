-- Overclock (assault rifle "secondary"): a timed buff with a price. For `duration`
-- seconds the rifle fires `fireRate` faster with `bloom` less recoil spread and every round
-- pierces `pierce` more enemies. Drawbacks: primary hits pay NO energy while it runs (it
-- cannot refuel itself), the magazine empties that much faster, and when it ends the rifle
-- must vent: it cannot fire for `ventTime` seconds.
--
-- config: energyCost, duration, fireRate (0.6 = +60%), bloom (-0.5), pierce (1), ventTime,
--         primeTime (activation animation), stances { prime, vent }, directives { hot, vent }
-- Uses: stat modifier "overclock" (attackSpeed, gunBloom), hook "gunShot" of gunfire.lua,
-- w.reGunLock (gunkit.lua). Animation (optional): emitters "overclock" (burst), "heat"
-- (active while hot), "vent" (active while venting), sounds "overclock", "overclockLoop",
-- "vent", global tag "reDirectives".
-- Draw data "overclock": { seq, state = "hot" | "vent", duration }.

require "/items/active/reweapons/reability.lua"
require "/items/active/reweapons/abilities/gun/gunkit.lua"

local Overclock = ReAbility.define("overclock", {})

function Overclock:init()
  self.phase = nil       -- nil | "hot" | "vent"
  self.remaining = 0
  self.seq = 0
end

function Overclock:setPhase(phase, duration)
  local w = self.weapon
  local c = self.config
  local directives = c.directives or {}
  self.phase = phase
  self.remaining = duration or 0
  self.seq = self.seq + 1
  w:setParticleEmitterActive("heat", phase == "hot")
  w:setParticleEmitterActive("vent", phase == "vent")
  pcall(animator.setGlobalTag, "reDirectives", phase and directives[phase] or "")
  if phase == "hot" then
    w:playSound("overclockLoop", -1)
  else
    w:stopSound("overclockLoop")
  end
  w:setDrawData("overclock", phase and { seq = self.seq, state = phase, duration = duration } or nil)
end

function Overclock:canStart()
  return self.phase == nil
end

function Overclock:run(atk)
  local w = self.weapon
  local c = self.config
  -- activation: a quick rack of the rifle, then the buff starts (the shot rhythm is never blocked for long)
  self:playSound("overclock")
  self:burstParticles("overclock")
  local prime = self:setStance("prime", 0.06)
  self:waitReal(c.primeTime or 0.16)
  local duration = (c.duration or 4) * self:stat("secondaryPower")
  w:addStatModifier("overclock", { attackSpeed = c.fireRate or 0.6, gunBloom = c.bloom or -0.5 }, duration)
  self:setPhase("hot", duration)
  self:setCancelable(true)
  self:waitReal(0.08)
end

function Overclock:interrupt(reason)
  -- interrupted during the activation: the energy is spent, the buff simply did not start
end

function Overclock:update(dt)
  local w = self.weapon
  reGun.tick(w)
  if not self.phase then return end
  self.remaining = self.remaining - dt
  if self.remaining > 0 then return end
  if self.phase == "hot" then
    local vent = self.config.ventTime or 1.0
    w:removeStatModifier("overclock")
    w.reGunLock = w.time + vent
    self:setPhase("vent", vent)
    w:playSound("vent")
    if w.state == "idle" then
      local stance = self:stance("vent")
      if stance then w:setStance(stance, 0.12) end
    end
  else
    self:setPhase(nil)
    if w.state == "idle" and w.stances.idle then w:setStance(w.stances.idle, 0.15) end
  end
end

-- Hook (gunfire.lua): rounds fired while hot pierce and glow.
function Overclock:gunShot(w, spec, atk)
  if self.phase ~= "hot" then return end
  spec.pierce = (spec.pierce or 0) + (self.config.pierce or 1)
  spec.lightColor = self.config.shotLight or {160, 80, 20}
  if self.config.hotProjectile then spec.type = self.config.hotProjectile end
end

-- Hook: no energy from primary hits while overclocked.
function Overclock:attackStart(w, atk)
  if self.phase == "hot" and atk.slot == "primary" then atk.energyMultiplier = 0 end
end

function Overclock:uninit()
  local w = self.weapon
  -- putting the rifle away ends the buff (and skips the vent: the cost was paid up front)
  w:removeStatModifier("overclock")
  w.reGunLock = nil
  if self.phase then self:setPhase(nil) end
end
