-- cook: eat_drunk visuals (copied look of FU's booze.lua, without its movement modifiers)
function init()
  effect.setParentDirectives(config.getParameter("directives", "fade=edcd5c=0.2"))
  if entity.entityType() == "player" then
    animator.setParticleEmitterOffsetRegion("statustext", { 0, 1, 0, 1 })
    animator.burstParticleEmitter("statustext")
  end
  local ok, cfg = pcall(root.itemConfig, "fumadnessresource")
  self.fu = ok and cfg ~= nil
  self.timer = 0
end

function update(dt)
  if not self.fu then return end
  self.timer = self.timer + dt
  if self.timer < 0.1 then return end
  self.timer = 0
  world.sendEntityMessage(entity.id(), "fu_specialAnimator.spawnParticle", {
    type = "textured", image = "/animations/blur/blur2.png", destructionAction = "fade", size = 1,
    layer = "front", variance = { rotation = 360, initialVelocity = { 0.0, 0.0 } },
    position = entity.position(), timeToLive = 0.75, destructionTime = 0.4
  })
end

function uninit() end
