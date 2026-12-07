-- cook: proc_blind (see cook_blind.statuseffect)
function init()
  effect.addStatModifierGroup({ { stat = "powerMultiplier", effectiveMultiplier = config.getParameter("multiplier", 0.7) } })
  effect.setParentDirectives(config.getParameter("directives", "fade=202020=0.35"))
end

function update(dt) end

function uninit() end
