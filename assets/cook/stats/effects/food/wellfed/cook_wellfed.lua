-- cook (C1): vanilla wellfed.lua without `status.setResourcePercentage("food", 1.0)` (see wellfed.statuseffect.patch).
function init()
  world.sendEntityMessage(entity.id(), "queueRadioMessage", "full")

  animator.setParticleEmitterOffsetRegion("healing", mcontroller.boundBox())
  animator.setParticleEmitterActive("healing", config.getParameter("particles", true))

  self.healingRate = 1.0 / config.getParameter("healTime", 60)

  script.setUpdateDelta(5)
end

function update(dt)
  status.modifyResourcePercentage("health", self.healingRate * dt)
end

function uninit()
end
