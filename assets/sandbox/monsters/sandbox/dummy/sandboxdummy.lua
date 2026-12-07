-- Arsenal sandbox training dummy (monster flavour = target type "creature").
require "/scripts/sandbox/arsenal/dummycore.lua"

function init()
  sandboxDummy.init(config.getParameter("sandboxDummy", {}))
  monster.setDamageOnTouch(false)
  monster.setAggressive(false)
  pcall(monster.setDamageTeam, { type = "enemy", team = 2 })
  pcall(monster.setDamageBar, "None")
  pcall(monster.setName, tostring(sandboxDummy.cfg.label or "Training Dummy"))
  pcall(monster.setDisplayNametag, true)
  script.setUpdateDelta(2)
end

-- called by the stand (world.callScriptedEntity) to find its dummy again
function sandboxDummyId()
  return sandboxDummy.cfg.id
end

function sandboxDummyAdopt(standId)
  sandboxDummy.cfg.standId = standId
end

function update(dt)
  sandboxDummy.update(dt)
end

function damage(args)
  sandboxDummy.poll()
end

function shouldDie()
  return sandboxDummy.shouldDie()
end

function die()
  sandboxDummy.die()
end

function uninit()
end
