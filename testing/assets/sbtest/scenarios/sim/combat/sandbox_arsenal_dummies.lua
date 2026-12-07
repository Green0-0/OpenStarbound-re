--! tier: sim
--! tags: combat, sandbox, monster, npc
--! description: Arsenal sandbox training dummies spawn, stay put, report damage (last / total / hits / DPS / peak), heal, reset; boss / NPC / weakness / fragile flavours; the attacking dummy hurts the player on its cadence
--! timeout: 1800
--! player: true

local LAYOUT = "/dungeons/sandbox/arsenal/sandbox_arsenal_layout.json"

scenario = {
  world = { type = "instance", name = "sandbox_arsenal", noMonsters = true },
  player = { species = "human" }
}

local function prop(id)
  return world.getProperty("sandboxArsenal.dummy." .. id)
end

local function call(t, entity, message, ...)
  local promise = world.sendEntityMessage(entity, message, ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "answers_" .. message, promise:error())
  return promise:result()
end

function scenario.run(t)
  local layout = root.assetJson(LAYOUT)
  local o, size = layout.origin, layout.imageSize
  t.world.keepAlive({ o[1] - 2, o[2] - 2, o[1] + size[1], o[2] + size[2] })
  t.wait(150)

  t.eq(world.getProperty("sandboxArsenal"), true, "world_is_marked_as_the_sandbox")

  -- ------------------------------------------------------------ every stand has its dummy
  local missing, byId = {}, {}
  for _, d in ipairs(layout.dummies) do
    local s = prop(d.dummyId)
    if type(s) ~= "table" or not s.entityId or not world.entityExists(s.entityId) then
      missing[#missing + 1] = d.dummyId
    else
      byId[d.dummyId] = s
    end
  end
  t.eq(#missing, 0, "every_stand_spawned_its_dummy")
  if #missing > 0 then t.log("missing dummies", table.concat(missing, ", ")) end
  t.require(byId.d10 and byId.npc and byId.boss and byId.fragile and byId.weak_fire, "key_dummies_exist")

  t.eq(world.entityType(byId.d10.entityId), "monster", "creature_dummy_is_a_monster")
  t.eq(world.entityType(byId.npc.entityId), "npc", "npc_dummy_is_an_npc")
  t.gt(t.world.stat(byId.boss.entityId, "reBoss"), 0, "boss_dummy_is_flagged_reBoss")
  t.eq(t.world.stat(byId.d10.entityId, "reBoss"), 0, "normal_dummy_is_not_a_boss")
  t.lt(t.world.stat(byId.weak_fire.entityId, "fireResistance"), 0, "fire_dummy_is_weak_to_fire")
  t.gt(t.world.health(byId.d10.entityId)[2], 100000, "dummy_has_a_huge_health_pool")
  t.check(world.entityCanDamage(t.world.playerId(), byId.d10.entityId), "player_can_damage_the_dummy")
  t.check(world.entityCanDamage(t.world.playerId(), byId.npc.entityId), "player_can_damage_the_npc_dummy")

  -- ------------------------------------------------------------ damage readout
  local id = byId.d10.entityId
  local pos0 = world.entityPosition(id)
  t.world.damage(id, 25)
  t.wait(12)
  local s = prop("d10")
  t.near(s.last, 25, 0.01, "last_hit_reported")
  t.near(s.total, 25, 0.01, "total_reported")
  t.eq(s.hits, 1, "hit_counted")
  t.near(s.dps, 25, 0.5, "dps_of_a_single_hit_uses_a_1s_floor")
  t.world.damage(id, 15)
  t.wait(12)
  s = prop("d10")
  t.near(s.last, 15, 0.01, "second_hit_is_the_last_hit")
  t.near(s.total, 40, 0.01, "total_accumulates")
  t.eq(s.hits, 2, "two_hits")
  t.near(s.peak, 40, 1.0, "peak_dps_tracks_the_best_window")
  local pos1 = world.entityPosition(id)
  t.near(pos1[1], pos0[1], 0.1, "dummy_did_not_move")
  t.lt(t.world.health(id)[1], t.world.health(id)[2], "dummy_is_hurt_right_after_the_hit")

  -- the NPC flavour reports the same way
  t.world.damage(byId.npc.entityId, 10)
  t.wait(12)
  t.near(prop("npc").total, 10, 0.01, "npc_dummy_reports_damage")

  -- DPS decays to 0 after the window, the pool refills, peak and total stay
  t.wait(330)
  s = prop("d10")
  t.near(s.dps, 0, 0.001, "dps_window_expires")
  t.near(s.peak, 40, 1.0, "peak_survives_the_window")
  t.near(t.world.health(id)[1], t.world.health(id)[2], 1, "dummy_healed_back_to_full")

  -- reset through the stand
  local after = call(t, s.standId, "sandboxDummyReset")
  t.eq(after.hits, 0, "reset_clears_hits")
  t.wait(8)
  t.near(prop("d10").total, 0, 0.001, "reset_published")

  -- ------------------------------------------------------------ fragile dummy: dies, counts the kill, respawns
  local fragile = byId.fragile.entityId
  t.world.damage(fragile, 5)
  t.wait(20)
  s = prop("fragile")
  t.eq(s.kills, 1, "fragile_dummy_counts_the_kill")
  t.near(s.total, 5, 0.01, "killing_hit_is_reported_in_full")
  t.check(t.waitUntil(function()
    local p = prop("fragile")
    return p and p.entityId and p.entityId ~= fragile and world.entityExists(p.entityId)
  end, 240, "fragile_respawn"), "fragile_dummy_respawns")

  -- ------------------------------------------------------------ the attacking dummy
  local turret
  for _, obj in ipairs(layout.objects) do
    if obj.name == "sandboxturret" then turret = world.objectAt({ obj.world[1], obj.world[2] }) end
  end
  t.require(turret ~= nil, "turret_exists")
  local st = call(t, turret, "sandboxTurretSet", { interval = 0.5, telegraph = 0.2, damage = 7, mode = "zone" })
  t.near(st.settings.interval, 0.5, 0.001, "turret_accepts_settings")
  t.world.playerSetPosition(layout.marks.turret_spot.position)
  t.wait(20)
  local hp0 = t.world.playerInfo().health
  t.wait(120)
  local info = t.world.playerInfo()
  t.require(not info.dead, "player_survives_the_turret")
  t.lt(info.health, hp0, "zone_attack_hurts_the_player")
  st = call(t, turret, "sandboxTurretGet")
  t.between(st.attacks, 2, 6, "turret_keeps_its_cadence")

  call(t, turret, "sandboxTurretSet", { mode = "shot", damage = 3 })
  local hp1 = t.world.playerInfo().health
  t.wait(120)
  info = t.world.playerInfo()
  t.require(not info.dead, "player_survives_the_shots")
  t.lt(info.health, hp1, "projectile_attack_hurts_the_player")
  call(t, turret, "sandboxTurretSet", { enabled = false })
  t.wait(40)
  local hp2 = t.world.playerInfo().health
  t.wait(90)
  t.check(t.world.playerInfo().health >= hp2, "disabled_turret_stops_attacking")

  -- ------------------------------------------------------------ the lab status effect runs on a player
  t.world.applyStatusEffect(t.world.playerId(), "sandboxarsenallab", 20)
  t.wait(30)
  local found = false
  for _, name in ipairs(t.world.statusEffects(t.world.playerId())) do
    if name == "sandboxarsenallab" then found = true end
  end
  t.check(found, "lab_effect_runs_on_the_player")
end
