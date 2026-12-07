-- See re_lightningfield.statuseffect. Runs every tick: movement control modifiers only
-- last one tick.

function init()
  script.setUpdateDelta(1)
  self.speed = config.getParameter("speedModifier", 1.25)
  self.fadeTime = config.getParameter("fadeTime", 1.5)
  self.fading = false
  animator.setAnimationState("clouds", "form")
  animator.setParticleEmitterActive("sparks", true)
  animator.playSound("form")
end

function update(dt)
  mcontroller.controlModifiers({ speedModifier = self.speed })

  -- timer cue: the cloud blinks while the buff runs out (and recovers when it is renewed)
  local fading = effect.duration() <= self.fadeTime
  if fading ~= self.fading then
    self.fading = fading
    animator.setAnimationState("clouds", fading and "fade" or "loop")
  end
end

function uninit()
end
