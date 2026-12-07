-- See re_trait_shield.statuseffect. Shows the damageAbsorption pool of its entity.

local function pool()
  if not status.isResource("damageAbsorption") then return 0 end
  return status.resource("damageAbsorption")
end

local function border(alpha)
  effect.setParentDirectives(string.format("border=2;%s%02x;00000000", self.color, math.floor(alpha + 0.5)))
end

function init()
  script.setUpdateDelta(2)
  self.color = config.getParameter("borderColor", "59c8ff")
  self.fullFraction = config.getParameter("fullFraction", 0.5)
  self.minAlpha = config.getParameter("minAlpha", 96)
  self.maxAlpha = config.getParameter("maxAlpha", 224)
  self.breakTime = config.getParameter("breakTime", 0.25)
  self.breaking = nil
  self.last = 0
  animator.setParticleEmitterOffsetRegion("motes", mcontroller.boundBox())
  animator.setParticleEmitterActive("motes", true)
  animator.setLightActive("shield", true)
end

function update(dt)
  local amount = pool()
  if amount > 0 then
    if self.breaking or self.last <= 0 then
      -- appeared (or came back while flickering out): chime once, restart the visuals
      animator.playSound("gain")
      animator.setParticleEmitterActive("motes", true)
      animator.setLightActive("shield", true)
    end
    self.breaking = nil
    self.last = amount
    local maxHealth = status.resourceMax("health") or 100
    local k = math.min(1, amount / math.max(1, maxHealth * self.fullFraction))
    border(self.minAlpha + (self.maxAlpha - self.minAlpha) * k)
    -- stay for as long as the pool lasts
    if effect.duration() < 2 then effect.modifyDuration(3) end
    return
  end

  if not self.breaking then
    self.breaking = self.breakTime
    self.last = 0
    animator.playSound("break")
    animator.setParticleEmitterActive("motes", false)
    animator.setLightActive("shield", false)
  end
  self.breaking = self.breaking - dt
  if self.breaking <= 0 then
    effect.setParentDirectives("")
    effect.expire()
  else
    -- flicker out
    border(math.floor(self.breaking * 40) % 2 == 0 and self.maxAlpha or 0)
  end
end

function uninit()
end
