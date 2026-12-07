-- See re_icefield.statuseffect.

require "/scripts/re/util.lua"

local function isBoss()
  if status.stat("reBoss") > 0 or status.statusProperty("reBoss", false) == true then return true end
  local boss = false
  pcall(function()
    if world.entityType(entity.id()) == "monster" then
      local params = root.monsterParameters(world.monsterType(entity.id()))
      local classes = (re.config().boss or {}).monsterClasses or {}
      boss = params ~= nil and re.contains(classes, params.monsterClass)
    end
  end)
  return boss
end

function init()
  script.setUpdateDelta(5)
  local slow = config.getParameter("slow", 0.5)
  self.slows = slow > 0 and not (config.getParameter("bossImmuneToSlow", true) and isBoss())
  local modifiers = { { stat = "reDamageTaken_ice", amount = config.getParameter("iceVulnerability", 0.35) } }
  if self.slows then modifiers[#modifiers + 1] = { stat = "reSlow", amount = slow } end
  effect.addStatModifierGroup(modifiers)
  effect.setParentDirectives("fade=9fdcff=0.18")
  keepSlow()
end

-- re_slow applies the speed modifier every tick; it only has to exist while we do.
function keepSlow()
  if self.slows then status.addEphemeralEffect("re_slow", 0.3) end
end

function update(dt)
  keepSlow()
end

function uninit()
end
