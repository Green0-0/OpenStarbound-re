--! tier: sim
--! tags: combat, projectile, status
--! description: Projectile damageSourceData reaches the target's applyDamageRequest (with sourcePosition) and comes back to the attacker in status.inflictedDamageSince, including extra notification keys; child projectiles inherit it
--! profiles: vanilla
--! timeout: 1800

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 }
}

local PROBE = {
  primaryScriptSources = { "/stats/monster_primary.lua", "/sbtest/fixtures/combat/statusprobe.lua" }
}

local function spawnProbed(t, pos, label)
  local id = t.world.spawnMonster("poptop", pos, {level = 1, aggressive = false, statusSettings = PROBE})
  t.require(id ~= nil, label .. "_spawned")
  return id
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  local attacker = spawnProbed(t, {sp[1] - 20, sp[2] + 1}, "attacker")
  local target = spawnProbed(t, {sp[1] + 10, sp[2] + 1}, "target")
  t.wait(60)
  local tp = t.world.position(target)
  local hp0 = t.world.health(target)[1]

  -- deliberately not shaped like re-weapon sourceData (no "re" key), so the re damage
  -- pipeline, when installed, leaves these hits alone
  local sourceData = { sbtest = true, weapon = "sbtest-weapon", attack = 7, nested = { origin = {sp[1] - 20, sp[2]} } }
  local start = {tp[1] - 12, tp[2] + 0.3}
  local bullet = t.world.spawnProjectile("sbtest_piercer", start, {1, 0}, {
      power = 10,
      damageTeam = {type = "indiscriminate", team = 0},
      damageSourceData = sourceData
    }, attacker)
  t.require(bullet ~= nil, "bullet_spawned")
  t.waitUntil(function() return not t.world.exists(bullet) end, 240, "bullet_reaped")
  t.wait(12) -- monster status scripts run every 5 ticks

  t.near(hp0 - t.world.health(target)[1], 10, 0.01, "target_damaged")

  -- TARGET side
  local requests = world.getProperty("sbtest.probe.requests." .. target)
  t.require(requests ~= nil and #requests == 1, "target_received_exactly_one_request")
  local request = requests[1]
  t.require(request.sourceData ~= nil, "request_has_sourceData")
  t.eq(request.sourceData.weapon, "sbtest-weapon", "request_sourceData_weapon")
  t.eq(request.sourceData.attack, 7, "request_sourceData_attack")
  t.eq(request.sourceData.sbtest, true, "request_sourceData_flag")
  t.near(request.sourceData.nested.origin[1], sp[1] - 20, 0.001, "request_sourceData_nested_value")
  t.eq(request.sourceEntityId, attacker, "request_source_entity_is_attacker")
  t.require(request.sourcePosition ~= nil, "request_has_sourcePosition")
  -- position of the projectile (the causing entity) when the hit was computed
  t.between(request.sourcePosition[1], start[1], tp[1] + 2, "request_sourcePosition_x_on_bullet_path")
  t.near(request.sourcePosition[2], start[2], 0.5, "request_sourcePosition_y_on_bullet_path")

  -- SOURCE side
  local inflicted = world.getProperty("sbtest.probe.inflicted." .. attacker)
  t.require(inflicted ~= nil and #inflicted == 1, "attacker_sees_exactly_one_notification")
  local notification = inflicted[1]
  t.eq(notification.targetEntityId, target, "notification_target")
  t.near(notification.damageDealt, 10, 0.01, "notification_damage")
  t.require(notification.sourceData ~= nil, "notification_has_sourceData")
  t.eq(notification.sourceData.weapon, "sbtest-weapon", "notification_sourceData_weapon")
  t.eq(notification.sourceData.attack, 7, "notification_sourceData_attack")
  t.eq(notification.sbtestExtra, 42, "notification_extra_scalar_key_survives")
  t.require(notification.sbtestNested ~= nil, "notification_extra_table_key_survives")
  t.eq(notification.sbtestNested.kind, "probe", "notification_extra_nested_string")
  t.eq(#notification.sbtestNested.values, 3, "notification_extra_nested_array")

  -- child projectiles inherit damageSourceData: sbtest_spawner (no damage itself)
  -- spawns one sbtest_area on death
  tp = t.world.position(target)
  local spawner = t.world.spawnProjectile("sbtest_spawner", {tp[1] - 3, tp[2] + 1}, {1, 0}, {
      power = 10,
      damageTeam = {type = "indiscriminate", team = 0},
      damageSourceData = { sbtest = true, weapon = "sbtest-weapon", attack = 9 }
    }, attacker)
  t.require(spawner ~= nil, "spawner_spawned")
  t.wait(45)
  requests = world.getProperty("sbtest.probe.requests." .. target)
  t.require(requests ~= nil and #requests == 2, "target_received_child_request")
  t.require(requests[2].sourceData ~= nil, "child_request_has_sourceData")
  t.eq(requests[2].sourceData.attack, 9, "child_inherits_sourceData")

  -- opt out
  tp = t.world.position(target)
  spawner = t.world.spawnProjectile("sbtest_spawner", {tp[1] - 3, tp[2] + 1}, {1, 0}, {
      power = 10,
      damageTeam = {type = "indiscriminate", team = 0},
      damageSourceData = { attack = 11 },
      actionOnReap = { {action = "projectile", type = "sbtest_area", inheritDamageFactor = 1.0, inheritSourceData = false} }
    }, attacker)
  t.require(spawner ~= nil, "optout_spawner_spawned")
  t.wait(45)
  requests = world.getProperty("sbtest.probe.requests." .. target)
  t.require(requests ~= nil and #requests == 3, "target_received_optout_request")
  t.check(requests[3].sourceData == nil, "inheritSourceData_false_child_has_no_sourceData")
end
