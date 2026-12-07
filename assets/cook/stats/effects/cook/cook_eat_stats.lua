-- cook: generic timed on-eat effect (eat_warm / eat_cool): stat modifiers from effectConfig.stats,
-- optional parent directives. Applied by /scripts/cook/queue.lua as an ephemeral effect.
function init()
  local stats = config.getParameter("stats", {})
  if #stats > 0 then effect.addStatModifierGroup(stats) end
  local directives = config.getParameter("directives")
  if directives then effect.setParentDirectives(directives) end
end

function update(dt) end

function uninit() end
