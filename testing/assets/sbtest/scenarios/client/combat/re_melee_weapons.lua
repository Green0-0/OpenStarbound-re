--! tier: client
--! tags: combat, reweapon, melee, visual
--! description: Screenshots of the four melee test weapons: every charged attack and every energy secondary mid-animation (spin slash, sword energy, plunge, spin jump, flurry, counter guard / parry, thunder slam, lightning field)
--! timeout: 4200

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
  t.check(s ~= nil and s.energy == s.energyMax, name .. "_refilled", s and s.energy)
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  c.closeWindows()

  -- a fresh stunned poptop `dx` blocks in front of the player; the cursor rests on it
  local target
  local function newTarget(dx)
    if target and world.entityExists(target) then t.world.remove(target) end
    t.require(c.waitGrounded(300), "grounded_before_target")
    local p = c.position()
    target = t.world.spawnMonster("poptop", { p[1] + dx, p[2] }, { level = 1, aggressive = false })
    t.require(type(target) == "number" and target ~= 0, "monster_spawned", target)
    t.require(t.waitUntil(function() return world.entityExists(target) end, 120, "monster_visible_on_client"), "monster_replicated")
    t.world.applyStatusEffect(target, "stun", 300)
    t.wait(20)
    c.aimAt(world.entityPosition(target) or { p[1] + dx, p[2] })
    t.wait(3)
  end
  local function chargeAndRelease(ticks)
    c.mouseDown("left")
    t.wait(ticks)
    c.mouseUp("left")
  end
  local function tap(button)
    c.mouseDown(button)
    t.wait(3)
    c.mouseUp(button)
  end
  local function lastKind(expect, name)
    local s = weaponState(t)
    t.check(s and s.lastAttack and s.lastAttack.kind == expect, name, s and s.lastAttack and s.lastAttack.kind)
    return s
  end

  -- ------------------------------------------------------------ Crescent Blade
  equip(t, c, "re_test_crescentblade")
  newTarget(3.5)
  c.screenshot("crescent_idle", { settle = 5 })
  chargeAndRelease(62)
  c.screenshot("crescent_spinslash_front", { settle = 6 })
  c.screenshot("crescent_spinslash_back", { settle = 8 })
  t.wait(60)
  lastKind("charged", "crescent_spin_slash_done")
  weaponState(t, "re.refill")
  tap("right")
  c.screenshot("crescent_swordenergy", { settle = 10 })
  t.wait(50)
  local s = lastKind("secondary", "crescent_sword_energy_done")
  t.check(s and math.abs(s.energy - 75) < 0.01, "crescent_sword_energy_cost", s and s.energy)

  -- ------------------------------------------------------------ Gale Blade
  equip(t, c, "re_test_galeblade")
  newTarget(2.5)
  chargeAndRelease(44)
  c.screenshot("gale_plunge_leap", { settle = 5 })
  c.screenshot("gale_plunge_dive", { settle = 5 })
  c.screenshot("gale_plunge_impact", { settle = 4 })
  t.wait(60)
  lastKind("charged", "gale_plunge_done")
  weaponState(t, "re.refill")
  tap("right")
  c.screenshot("gale_spinjump", { settle = 12 })
  t.wait(20)
  -- once more in mid-air
  tap("right")
  c.screenshot("gale_spinjump_air", { settle = 10 })
  s = lastKind("secondary", "gale_spin_jump_done")
  t.check(s and math.abs(s.energy - 20) < 0.01, "gale_two_spin_jumps_cost", s and s.energy)
  t.require(c.waitGrounded(300), "landed_after_spin_jumps")
  t.wait(30)

  -- ------------------------------------------------------------ Ward Spear
  equip(t, c, "re_test_wardspear")
  newTarget(4)
  chargeAndRelease(56)
  c.screenshot("spear_flurry", { settle = 14 })
  t.wait(80)
  lastKind("charged", "spear_flurry_done")
  weaponState(t, "re.refill")
  newTarget(3)
  -- guard, held past the counter window
  c.mouseDown("right")
  c.screenshot("spear_counter_window", { settle = 4 })
  c.screenshot("spear_counter_hold", { settle = 16 })
  c.mouseUp("right")
  t.wait(40)
  -- parry: a real enemy projectile arrives while the counter window is open
  -- (t.world.damage cannot be used here: on the server the player is a slave entity)
  weaponState(t, "re.refill")
  local hp = status.resource("health")
  local pos = c.position()
  c.mouseDown("right")
  t.world.spawnProjectile("standardbullet", { pos[1] + 2.5, pos[2] }, { -1, 0 }, { power = 10, speed = 25, timeToLive = 1 }, target)
  c.screenshot("spear_counter_parry", { settle = 7 })
  c.mouseUp("right")
  t.wait(50)
  s = weaponState(t)
  t.check(s and s.lastAttack and math.abs((s.lastAttack.lastDamage or 0) - 30) < 0.01, "spear_counter_strike_happened", s and s.lastAttack and s.lastAttack.lastDamage)
  t.check(s and s.energy > 50, "spear_parry_restored_energy", s and s.energy)
  t.check(math.abs(status.resource("health") - hp) < 0.001, "spear_parry_took_no_damage", status.resource("health"))

  -- ------------------------------------------------------------ Storm Hammer
  equip(t, c, "re_test_stormhammer")
  newTarget(3.5)
  chargeAndRelease(74)
  c.screenshot("hammer_thunderslam", { settle = 9 })
  c.screenshot("hammer_thunderslam_wave", { settle = 6 })
  t.wait(60)
  lastKind("charged", "hammer_thunder_slam_done")
  weaponState(t, "re.refill")
  newTarget(3.5)
  tap("right")
  c.screenshot("hammer_skyslash", { settle = 9 })
  t.wait(40)
  s = lastKind("secondary", "hammer_lightning_field_done")
  t.check(s and math.abs(s.energy - 60) < 0.01, "hammer_lightning_field_cost", s and s.energy)
  c.screenshot("hammer_field_clouds", { settle = 5 })
  -- a smash inside the field: the lightning strike follows the hit
  tap("left")
  c.screenshot("hammer_lightning_strike", { settle = 19 })
  t.wait(60)
  c.aimAt(nil)
  c.screenshot("hammer_field_after", { settle = 5 })
end
