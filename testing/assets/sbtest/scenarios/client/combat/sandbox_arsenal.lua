--! tier: client
--! tags: combat, movement, sandbox, visual
--! description: Screenshots of every station of the Arsenal & Movement Lab (instance world sandbox_arsenal) and of its panes; a reference sword hit shows up on the dummy's readout board
--! timeout: 5400

-- The debug scenario framework cannot be launched from the client tier, so this enters the
-- instance world directly. Everything interactive lives in world objects and standalone
-- panes, which is exactly what is exercised here; the scenario host script
-- (/debugscenarios/arsenal/arsenal.lua: hint, hotkeys, automatic HUD) is not.

local LAYOUT = "/dungeons/sandbox/arsenal/sandbox_arsenal_layout.json"
local UI = "/debugscenarios/arsenal/ui/"

scenario = {
  world = { type = "instance", name = "sandbox_arsenal" }
}

local function goto_(t, c, pos, camera)
  testing.movePlayer(pos)
  t.wait(30)
  c.waitGrounded(120)
  c.setCamera(camera or { pos[1], pos[2] + 4 })
  t.wait(20)
end

local function pane(t, c, name, shot)
  player.interact("ScriptPane", UI .. name .. ".config")
  t.wait(30)
  c.screenshot(shot or ("pane_" .. name), { settle = 5 })
  c.closeWindows()
  t.wait(5)
end

function scenario.run(t)
  local c = t.client
  local layout = root.assetJson(LAYOUT)
  t.require(type(layout) == "table" and type(layout.marks) == "table", "layout_file_loads")
  t.require(c.waitGrounded(600), "grounded")
  c.closeWindows()
  local m = layout.marks
  local function at(name) return m[name].position end

  -- ------------------------------------------------------------ hub
  goto_(t, c, at("station_hub"), { at("station_hub")[1] + 18, at("station_hub")[2] + 3 })
  t.check(world.getProperty("sandboxArsenal") == true, "world_property_reaches_the_client")
  c.setZoom(2)
  local hub = c.screenshot("hub", { settle = 10 })
  c.checkNotBlank(hub, "hub_not_blank")
  c.setZoom(3)

  -- the lab effect + its telemetry (what the panes rely on)
  status.setPersistentEffects("sandboxarsenal", { "sandboxarsenallab" })
  status.setStatusProperty("sandboxArsenal.telemetryUntil", world.time() + 600)
  t.wait(30)
  local telemetry = status.statusProperty("sandboxArsenal.telemetry")
  t.check(type(telemetry) == "table" and telemetry.onGround == true, "lab_effect_publishes_telemetry")
  t.check(type(telemetry) == "table" and telemetry.hasQueries == true, "mcontroller_air_ground_queries_reachable")
  t.check(type(status.statusProperty("sandboxArsenal.base")) == "table", "lab_effect_publishes_base_parameters")

  -- panes (standalone)
  pane(t, c, "cards")
  pane(t, c, "teleport")
  c.equip({ name = "re_ref_sword", count = 1, parameters = jobject() })
  t.wait(30)
  pane(t, c, "traiteditor")
  pane(t, c, "weaponconsole")

  -- ------------------------------------------------------------ training range
  local fire = layout.firingLine
  goto_(t, c, fire, { fire[1] - 14, fire[2] + 6 })
  c.setZoom(2)
  c.screenshot("range_distance_lane", { settle = 10 })
  c.setZoom(3)

  -- hit the melee dummy with the reference sword: the board and the world property update
  local melee
  for _, d in ipairs(layout.dummies) do if d.dummyId == "melee" then melee = d end end
  t.require(melee ~= nil, "melee_dummy_in_layout")
  goto_(t, c, { melee.world[1] + 3.0, fire[2] }, { melee.world[1] + 1, fire[2] + 3 })
  t.require(t.waitUntil(function()
    local s = world.getProperty("sandboxArsenal.dummy.melee")
    return type(s) == "table" and s.entityId and world.entityExists(s.entityId)
  end, 300, "melee_dummy_visible"), "melee_dummy_spawned")
  c.aimAt({ melee.world[1] + 0.5, fire[2] })
  for _ = 1, 3 do
    c.mouseDown("left") t.wait(3) c.mouseUp("left")
    t.wait(40)
  end
  local s = world.getProperty("sandboxArsenal.dummy.melee")
  t.check(type(s) == "table" and (s.hits or 0) >= 1, "sword_hits_reach_the_readout", s and s.hits)
  t.check(type(s) == "table" and (s.total or 0) > 0, "readout_total_positive", s and s.total)
  c.screenshot("range_dummy_board_after_hits", { settle = 2 })
  pane(t, c, "range")

  goto_(t, c, at("station_types"))
  c.screenshot("range_target_types", { settle = 10 })
  goto_(t, c, at("cluster_spot"), { at("cluster_spot")[1] - 10, at("cluster_spot")[2] + 3 })
  c.screenshot("range_cluster", { settle = 10 })
  goto_(t, c, at("cover_spot"), { at("cover_spot")[1] - 10, at("cover_spot")[2] + 3 })
  c.screenshot("range_cover", { settle = 10 })

  -- the attacking dummy: telegraph + hit, and the player takes damage (not an admin)
  status.clearPersistentEffects("sandboxarsenalgod")
  status.setResourcePercentage("health", 1)
  goto_(t, c, at("turret_spot"), { at("turret_spot")[1] - 3, at("turret_spot")[2] + 3 })
  local hp0 = status.resource("health")
  t.wait(200)
  c.screenshot("range_turret", { settle = 1 })
  t.lt(status.resource("health"), hp0, "attacking_dummy_hurts_the_player")
  player.interact("ScriptPane", UI .. "turret.config")
  t.wait(40)
  c.screenshot("pane_turret", { settle = 2 })
  c.closeWindows()
  status.setPersistentEffects("sandboxarsenalgod", { { stat = "invulnerable", amount = 1 } })
  status.setResourcePercentage("health", 1)

  -- ------------------------------------------------------------ arena
  goto_(t, c, at("station_arena"), { at("station_arena")[1] + 22, at("station_arena")[2] + 8 })
  c.setZoom(2)
  c.screenshot("arena", { settle = 10 })
  c.setZoom(3)

  -- ------------------------------------------------------------ movement course
  player.interact("ScriptPane", UI .. "movehud.config")
  goto_(t, c, at("station_sprint"), { at("station_sprint")[1] + 20, at("station_sprint")[2] + 3 })
  c.aimAt({ at("station_sprint")[1] + 30, at("station_sprint")[2] })
  c.setCamera(nil)
  c.holdBind("PlayerRight")
  t.wait(50)
  c.screenshot("course_sprint_running_hud", { settle = 0 })
  local running = status.statusProperty("sandboxArsenal.telemetry")
  t.check(type(running) == "table" and math.abs(running.velocity[1]) > 10, "telemetry_shows_run_speed", running and running.velocity[1])
  c.releaseBind("PlayerRight")
  c.releaseAll()
  t.wait(30)

  goto_(t, c, at("jump_ruler"), { at("jump_ruler")[1], at("jump_ruler")[2] + 3 })
  c.jump(30)
  t.wait(8)
  c.screenshot("course_jump_ruler", { settle = 0 })
  t.wait(60)
  local jumped = status.statusProperty("sandboxArsenal.telemetry")
  t.check(type(jumped) == "table" and (jumped.jumpHeight or 0) > 5, "telemetry_measures_the_jump", jumped and jumped.jumpHeight)

  -- live tuning: a lower jumpSpeed override takes effect
  status.setStatusProperty("sandboxArsenal.move", { enabled = true, params = { airJumpProfile = { jumpSpeed = 21 } } })
  t.wait(10)
  c.jump(30)
  t.wait(70)
  local tuned = status.statusProperty("sandboxArsenal.telemetry")
  t.check(type(tuned) == "table" and (tuned.jumpHeight or 9) < 3.5, "movement_override_changes_the_jump", tuned and tuned.jumpHeight)
  player.interact("ScriptPane", UI .. "movement.config")
  t.wait(30)
  c.screenshot("pane_movement_tuning", { settle = 5 })
  status.setStatusProperty("sandboxArsenal.move", nil)
  c.closeWindows()

  for _, shot in ipairs({
    { "station_slopes", "course_slopes", 14 }, { "station_gaps", "course_gaps", 22 },
    { "station_coyote", "course_coyote_buffer", 10 }, { "station_corner", "course_corner_correction", 14 },
    { "station_lanea_end", "course_tower_entrance", 0 }, { "fall24", "tower_ledge_24", 0 }
  }) do
    local p = at(shot[1])
    goto_(t, c, p, { p[1] + shot[3], p[2] + 3 })
    c.screenshot(shot[2], { settle = 10 })
  end

  -- teleport through the lab effect (what the teleport pane does)
  local target = at("station_tower")
  status.setStatusProperty("sandboxArsenal.teleport", { position = target, seq = 12345 })
  t.wait(30)
  local p = c.position()
  t.near(p[1], target[1], 1.0, "lab_teleport_moves_the_player_x")
  t.near(p[2], target[2], 1.0, "lab_teleport_moves_the_player_y")
  c.setCamera({ target[1], target[2] + 14 })
  c.setZoom(2)
  c.screenshot("tower_bottom", { settle = 10 })
end
