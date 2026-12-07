--! tier: client
--! tags: combat, reweapon, traits, visual
--! description: Screenshots of the projectile / charge traits on re_ref_staff: flying weapon out at the cursor, overcharge cue on the charge bar (half and maxed), bolts homing in a curve, on-hit blast; auto-aim reticle and stored-charge ghost bar
--! timeout: 3600

scenario = {
  world = { type = "arena" }
}

local function weaponState(t)
  local promise = world.sendEntityMessage(player.id(), "re.weaponState")
  for _ = 1, 10 do
    if promise:finished() then break end
    t.wait(1)
  end
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

local function equip(t, c, name, traits)
  local list = {}
  for _, id in ipairs(traits) do list[#list + 1] = { id = id, source = "bound" } end
  c.equip({ name = name, count = 1, parameters = { reTraits = list } })
  t.wait(30)
  local item = player.primaryHandItem()
  t.check(item ~= nil and item.name == name, name .. "_in_hand", item and item.name)
  local s = weaponState(t)
  t.check(s ~= nil and #(s.traits or {}) == #traits, name .. "_traits_active", s and #(s.traits or {}))
  return s
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()
  c.closeWindows()

  -- two enemies side by side: the second is inside the 2.5 block burst of the first
  local a = t.world.spawnMonster("poptop", { p[1] + 9, p[2] }, { level = 1, aggressive = false })
  local b = t.world.spawnMonster("poptop", { p[1] + 10.5, p[2] }, { level = 1, aggressive = false })
  t.require(type(a) == "number" and type(b) == "number", "monsters_spawned")
  t.require(t.waitUntil(function() return world.entityExists(a) and world.entityExists(b) end, 120, "monsters_visible_on_client"), "monsters_replicated")
  t.world.applyStatusEffect(a, "stun", 300)
  t.world.applyStatusEffect(b, "stun", 300)

  -- ------------------------------------------------------------ flying weapon + overcharge + homing + blast
  equip(t, c, "re_ref_staff", { "re_flying_weapon", "re_overcharge", "re_homing_enemy", "re_blast_hit" })
  -- cursor up and to the right, away from the enemies: the staff hovers 7 blocks out,
  -- the bolts are cast upward and have to curve down into the enemies
  local cursor = { p[1] + 9, p[2] + 10 }
  c.aimAt(cursor)
  t.wait(40)
  c.screenshot("flying_weapon_out", { settle = 1 })
  c.aimAt({ p[1] + 3, p[2] + 2 })
  t.wait(4)
  c.screenshot("flying_weapon_returning", { settle = 1 })
  c.aimAt(cursor)
  t.wait(30)

  c.mouseDown("left")
  t.wait(45)
  c.screenshot("flying_weapon_charging", { settle = 1 })
  t.wait(45)                                       -- ~1.5 s: bar full, overcharge fill half way
  c.screenshot("overcharge_bar_half", { settle = 1 })
  t.wait(45)                                       -- > 2 s: overcharge maxed (rim + end caps)
  c.screenshot("overcharge_bar_max", { settle = 1 })
  c.mouseUp("left")
  t.wait(2)
  c.screenshot("overcharge_release_burst", { settle = 1 })
  -- the cast: bolts leave the flying staff and curve toward the enemies; the first hit bursts
  for i = 1, 5 do
    t.wait(3)
    c.screenshot("homing_curve_and_blast_" .. i, { settle = 1 })
  end
  t.wait(40)
  local s = weaponState(t)
  t.check(s and s.attackCount == 1 and s.lastAttack.kind == "charged", "overcharged_cast_done", s and s.attackCount)
  t.check(s and math.abs(s.lastAttack.damageMultiplier - 2.4) < 0.01, "overcharge_maxed_plus_100_percent", s and s.lastAttack.damageMultiplier)
  t.check(s and s.lastAttack.hits > 0, "homing_bolts_hit_an_enemy", s and s.lastAttack.hits)
  local promise = world.sendEntityMessage(player.id(), "re.blastHit")
  t.wait(2)
  local burst = promise:finished() and promise:succeeded() and promise:result() or nil
  t.check(burst and burst.count > 0, "hits_burst", burst and burst.count)

  -- ------------------------------------------------------------ auto aim reticle + stored charge ghost bar
  -- (the overcharged cast usually kills both enemies: a fresh one for the reticle)
  local d = t.world.spawnMonster("poptop", { p[1] + 8, p[2] }, { level = 1, aggressive = false })
  t.require(type(d) == "number", "second_monster_spawned")
  t.require(t.waitUntil(function() return world.entityExists(d) end, 120, "second_monster_visible_on_client"), "second_monster_replicated")
  t.world.applyStatusEffect(d, "stun", 300)
  equip(t, c, "re_ref_staff", { "re_auto_aim", "re_charge_store", "re_flying_weapon" })
  c.aimAt({ p[1] - 8, p[2] + 6 })                  -- the cursor points away from the enemies
  t.wait(40)
  c.screenshot("auto_aim_reticle_flying_weapon", { settle = 1 })
  c.mouseDown("left")
  t.wait(36)
  c.mouseUp("left")                                -- cancelled at ~60%: stored
  t.wait(50)
  c.screenshot("stored_charge_ghost_bar", { settle = 1 })
  c.mouseDown("left")
  t.wait(6)
  c.screenshot("stored_charge_resumed_bar", { settle = 1 })
  t.wait(40)
  c.mouseUp("left")
  t.wait(60)
  s = weaponState(t)
  t.check(s and s.attackCount == 1, "stored_charge_completed_by_a_short_hold", s and s.attackCount)
  c.aimAt(nil)
end
