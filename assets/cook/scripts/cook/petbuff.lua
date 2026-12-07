-- cook: uti_pets (buffs.md 8). Status effect cook_uti_pets_<n> applied by the player's
-- /scripts/cook/bodyhooks.lua to nearby friendly monsters and NPCs (pets, crew) every 2 s.
-- effectConfig.bonus = fraction: +bonus damage (powerMultiplier) and +bonus defense
-- (reDamageTaken = 1/(1+bonus) - 1, read by /scripts/re/damagepipeline.lua for every request).
function init()
  local bonus = config.getParameter("bonus", 0)
  effect.addStatModifierGroup({
    { stat = "powerMultiplier", effectiveMultiplier = 1 + bonus },
    { stat = "reDamageTaken", amount = 1 / (1 + bonus) - 1 }
  })
end

function update(dt)
end
