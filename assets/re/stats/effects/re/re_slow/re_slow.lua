-- See re_slow.statuseffect. Runs every tick: movement control modifiers only last one tick.

function init()
  script.setUpdateDelta(1)
  self.maxSlow = config.getParameter("maxSlow", 0.9)
end

function update(dt)
  local slow = status.stat("reSlow")
  if slow > 0 then
    local factor = 1 - math.min(slow, self.maxSlow)
    mcontroller.controlModifiers({ speedModifier = factor, airJumpModifier = 0.5 + 0.5 * factor })
    effect.setParentDirectives(string.format("fade=7fd4ff=%.2f", 0.25 * math.min(1, slow)))
  else
    effect.setParentDirectives("")
  end
end

function uninit()
end
