--! tier: client
--! tags: combat, reweapon, staff, visual
--! description: Screenshots of the four test staves: charge glow, every charged cast mid-effect (Icicle Wave, Flare Bomb + explosion, Hurricane, Tendril Shot) and every secondary mid-effect (Ice Field, Ember Ring, Updraft, Tentacle Unleash)
--! timeout: 4800

scenario = {
  world = { type = "arena" }
}

local function weaponState(t, message, ...)
  local promise = world.sendEntityMessage(player.id(), message or "re.weaponState", ...)
  for _ = 1, 10 do
    if promise:finished() then break end
    t.wait(1)
  end
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

local function equip(t, c, name)
  c.equip({ name = name, count = 1, parameters = jobject() })
  t.wait(30)
  local item = player.primaryHandItem()
  t.check(item ~= nil and item.name == name, name .. "_in_hand", item and item.name)
  local s = weaponState(t, "re.refill")
  t.check(s ~= nil and s.category == "staff", name .. "_state_message")
  t.wait(5)
end

-- Holds left for `hold` ticks (full charge), releases, and takes the listed screenshots:
-- shots = { { ticksAfterRelease, name }, ... } in ascending order.
local function castShots(t, c, hold, chargeShot, shots)
  c.mouseDown("left")
  t.wait(math.floor(hold / 2))
  if chargeShot then c.screenshot(chargeShot .. "_half", { settle = 1 }) end
  t.wait(hold - math.floor(hold / 2))
  if chargeShot then c.screenshot(chargeShot .. "_full", { settle = 1 }) end
  c.mouseUp("left")
  local at = 0
  for _, shot in ipairs(shots) do
    t.wait(math.max(0, shot[1] - at - 1))
    c.screenshot(shot[2], { settle = 1 })
    at = shot[1]
  end
end

local function secondaryShots(t, c, shots)
  c.mouseDown("right") t.wait(3) c.mouseUp("right")
  local at = 3
  for _, shot in ipairs(shots) do
    t.wait(math.max(0, shot[1] - at - 1))
    c.screenshot(shot[2], { settle = 1 })
    at = shot[1]
  end
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()
  c.closeWindows()

  local function dummy(dx)
    local id = t.world.spawnMonster("poptop", { p[1] + dx, p[2] }, { level = 1, aggressive = false })
    t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
    t.require(t.waitUntil(function() return world.entityExists(id) end, 120, "monster_visible_on_client"), "monster_replicated")
    t.world.applyStatusEffect(id, "stun", 600)
    return id
  end
  local function aimAt(id, fallback)
    local pos = id and world.entityExists(id) and world.entityPosition(id)
    c.aimAt(pos or fallback)
  end

  -- ------------------------------------------------------------ ice
  local m = dummy(8)
  equip(t, c, "re_test_icestaff")
  aimAt(m, { p[1] + 8, p[2] })
  c.screenshot("icestaff_idle", { settle = 5 })
  castShots(t, c, 62, "icestaff_charge", { { 2, "iciclewave_cast" }, { 10, "iciclewave_mid" }, { 22, "iciclewave_end" } })
  t.wait(40)
  local s = weaponState(t)
  t.check(s and s.lastAttack and s.lastAttack.kind == "charged", "icicle_wave_cast", s and s.attackCount)
  weaponState(t, "re.refill")
  secondaryShots(t, c, { { 12, "icefield_spreading" }, { 45, "icefield_settled" } })
  t.wait(30)
  castShots(t, c, 62, nil, { { 9, "iciclewave_in_icefield" } })
  t.wait(270)
  c.screenshot("icefield_fading", { settle = 1 })
  t.wait(60)
  if world.entityExists(m) then t.world.remove(m) end

  -- ------------------------------------------------------------ fire
  m = dummy(17)
  equip(t, c, "re_test_firestaff")
  c.aimAt({ p[1] + 10, p[2] + 0.5 })
  castShots(t, c, 80, "firestaff_charge", { { 6, "flarebomb_fast" }, { 35, "flarebomb_slowing" }, { 57, "flarebomb_explosion" }, { 64, "flarebomb_explosion_late" } })
  t.wait(50)
  if world.entityExists(m) then t.world.remove(m) end
  m = dummy(3.5)
  weaponState(t, "re.refill")
  aimAt(m, { p[1] + 4, p[2] })
  secondaryShots(t, c, { { 9, "emberring_start" }, { 15, "emberring_full" }, { 24, "emberring_fading" } })
  t.wait(60)
  if world.entityExists(m) then t.world.remove(m) end

  -- ------------------------------------------------------------ wind
  m = dummy(11)
  equip(t, c, "re_test_windstaff")
  aimAt(m, { p[1] + 11, p[2] })
  castShots(t, c, 74, "windstaff_charge", { { 8, "hurricane_thrown" }, { 60, "hurricane_grinding" }, { 125, "hurricane_fading" } })
  t.wait(40)
  if world.entityExists(m) then t.world.remove(m) end
  m = dummy(2.5)
  weaponState(t, "re.refill")
  secondaryShots(t, c, { { 6, "updraft_launch" }, { 16, "updraft_rising" } })
  -- charge in the air after the updraft: hangs
  c.mouseDown("left")
  t.wait(40)
  c.screenshot("updraft_air_charge", { settle = 1 })
  c.mouseUp("left")
  t.require(c.waitGrounded(300), "landed_after_updraft")
  t.wait(20)
  if world.entityExists(m) then t.world.remove(m) end

  -- ------------------------------------------------------------ tentacle
  m = dummy(6)
  equip(t, c, "re_test_tentaclestaff")
  aimAt(m, { p[1] + 6, p[2] })
  castShots(t, c, 50, "tentaclestaff_charge", { { 3, "tendrilshot_fan" }, { 7, "tendrilshot_hit" } })
  t.wait(40)
  weaponState(t, "re.refill")
  aimAt(m, { p[1] + 6, p[2] })
  secondaryShots(t, c, { { 11, "tentacle_erupting" }, { 22, "tentacle_stab" }, { 80, "tentacle_thrashing" }, { 205, "tentacle_retracting" } })
  t.wait(40)
  s = weaponState(t)
  t.check(s and s.lastAttack and s.lastAttack.kind == "secondary", "tentacle_unleash_used", s and s.lastAttack and s.lastAttack.kind)
  c.aimAt(nil)
end
