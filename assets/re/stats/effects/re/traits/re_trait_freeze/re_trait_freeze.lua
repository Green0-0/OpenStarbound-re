-- See re_trait_freeze.statuseffect. Runs every tick: movement modifiers last one tick.

local function hold()
  if status.isResource("stunned") then
    status.setResource("stunned", math.max(status.resource("stunned"), effect.duration()))
  end
end

function init()
  script.setUpdateDelta(1)
  animator.setParticleEmitterOffsetRegion("icetrail", mcontroller.boundBox())
  animator.setParticleEmitterActive("icetrail", true)
  animator.playSound("freeze")
  effect.setParentDirectives(config.getParameter("directives", "fade=7fd8ff=0.6"))
  -- flyers hang where they are, everything else keeps falling
  self.floating = mcontroller.baseParameters().gravityEnabled == false
  hold()
  if self.floating then mcontroller.setVelocity({0, 0}) else mcontroller.setXVelocity(0) end
end

function update(dt)
  hold()
  mcontroller.controlModifiers({ movementSuppressed = true, facingSuppressed = true, jumpingSuppressed = true })
  if self.floating then mcontroller.setVelocity({0, 0}) else mcontroller.setXVelocity(0) end
end

function uninit()
end
