-- Arsenal sandbox training dummy (NPC flavour = target type "npc"). A hostile humanoid that
-- stands still and never attacks. Deliberately does not use bmain.lua / behaviours.
require "/scripts/sandbox/arsenal/dummycore.lua"

function init()
  sandboxDummy.init(config.getParameter("sandboxDummy", {}))
  pcall(npc.setDamageTeam, { type = "enemy", team = 2 })
  pcall(npc.setAggressive, false)
  pcall(npc.setDamageOnTouch, false)
  pcall(npc.setInteractive, false)
  pcall(npc.setName, tostring(sandboxDummy.cfg.label or "Training Dummy (NPC)"))
  pcall(npc.setDisplayNametag, true)
  script.setUpdateDelta(2)
end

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

function interact(args)
end

function uninit()
end
