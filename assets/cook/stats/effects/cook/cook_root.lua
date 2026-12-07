-- cook: proc_entangle root. Movement controls last one tick: runs every tick.
function init()
  script.setUpdateDelta(1)
  effect.setParentDirectives(config.getParameter("directives", "fade=3f8f2f=0.35"))
  self.floating = mcontroller.baseParameters().gravityEnabled == false
end

function update(dt)
  mcontroller.controlModifiers({ movementSuppressed = true, jumpingSuppressed = true })
  if self.floating then mcontroller.setVelocity({0, 0}) else mcontroller.setXVelocity(0) end
end

function uninit() end
