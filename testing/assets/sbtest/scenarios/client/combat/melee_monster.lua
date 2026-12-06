--! tier: client
--! tags: combat, monster, smoke
--! description: Equips a vanilla broadsword, swings at a monster spawned via t.world using real mouse input, checks damage
--! timeout: 1800

scenario = {
  world = { type = "arena" }
}

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()

  local eq = c.equip({ name = t.param("weapon", "ironbroadsword"), count = 1, parameters = jobject() })
  t.log("equipped", eq)
  t.wait(20)
  t.check(player.primaryHandItem() ~= nil, "weapon_in_hand", player.primaryHandItem())

  local target = { p[1] + 4, p[2] }
  local id = t.world.spawnMonster(t.param("monster", "poptop"), target, { level = 1, aggressive = false })
  t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
  t.require(t.waitUntil(function() return world.entityExists(id) end, 120, "monster_visible_on_client"), "monster_replicated")
  local hp0 = t.world.health(id)
  t.log("monster health before", hp0)
  t.require(hp0 ~= nil and hp0[1] > 0, "monster_has_health", hp0)

  c.closeWindows() -- mod popups (FU) would swallow the clicks
  c.screenshot("before_attack", { settle = 5 })

  -- Swing a few times at the monster with the real primary-fire input.
  local hit = false
  local midShot = false
  for swing = 1, 6 do
    local mpos = world.entityPosition(id)
    if not mpos then break end
    c.aimAt(mpos)
    t.wait(2)
    c.mouseDown("left")
    for i = 1, 20 do
      t.wait(1)
      if not midShot and i == 8 then c.screenshot("mid_swing", { settle = 1 }) midShot = true end
    end
    c.mouseUp("left")
    t.wait(10)
    local hp = t.world.health(id)
    if hp == nil or hp[1] < hp0[1] then hit = true break end
  end
  local hp1 = t.world.health(id)
  t.log("monster health after", hp1)
  t.check(hit, "monster_damaged", string.format("before %s after %s", sb.printJson(hp0), sb.printJson(hp1)))
  if hp1 then t.metric("damage_dealt", hp0[1] - hp1[1]) else t.metric("damage_dealt", hp0[1]) end
  c.aimAt(nil)
  c.screenshot("after_attack", { settle = 5 })
end
