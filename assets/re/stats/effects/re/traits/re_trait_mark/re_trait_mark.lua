-- See re_trait_mark.statuseffect.

function init()
  animator.setParticleEmitterOffsetRegion("sparkles", mcontroller.boundBox())
  animator.setParticleEmitterActive("sparkles", true)
  animator.setLightActive("mark", true)
  effect.setParentDirectives(config.getParameter("directives", "border=2;ffe46bc0;ffe46b00"))
end

function update(dt)
end

function uninit()
end
