--! tier: sim
--! tags: combat, item, projectile, reweapon, traits, legendary
--! description: legend_orbiting_blades: blades cap at 5 and respawn one per 2.5 s; a swing that hits launches nothing; a missed swing with an enemy near the cursor launches one blade that deals 50% of the swing; a wall between player and target stops the blade
--! timeout: 3000
--! player: true

scenario = {
  world = { type = "arena", size = {300, 120}, floor = 40 },
  player = { species = "human" }
}

-- ---------------------------------------------------------------- helpers

-- Entity message to the held re-weapon ("re.weaponState", "re.refill", trait debug messages).
local function message(t, name, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), name, ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. name, promise:error())
  return promise:result()
end

local function weaponState(t) return message(t, "re.weaponState") end

-- Equips `item` with one bound trait and extra instance parameters.
local function equip(t, item, trait, extra)
  local parameters = { reTraits = { { id = trait, source = "bound" } } }
  for k, v in pairs(extra or {}) do parameters[k] = v end
  t.require(t.world.playerEquip("primary", { name = item, count = 1, parameters = parameters }), "equipped_" .. item)
  t.wait(20)
  local s = weaponState(t)
  t.eq((s.traits or {})[1], trait, "trait_active")
  return s
end

-- A stunned, passive poptop (60 hp, no protection) at `pos`.
local function spawnTarget(t, pos)
  local id = t.world.spawnMonster("poptop", pos, { level = 1, aggressive = false })
  t.require(id ~= nil, "target_spawned")
  t.wait(30)
  t.world.applyStatusEffect(id, "stun", 120)
  t.wait(5)
  return id
end

local function hp(t, id) return t.world.health(id)[1] end

local function blades(t) return message(t, "re.legendBlades") end

-- A tap: one basic swing aimed at `aim`.
local function tap(t, aim)
  t.world.playerAim(aim)
  t.wait(3)
  t.world.playerFire("primary", 3, aim)
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 20, sp[2]})
  t.wait(10)
  -- the item remembers its blades: start with 4 so the respawn is observable at once
  equip(t, "re_ref_sword", "legend_orbiting_blades", { reLegendBlades = 4 })
  local pp = t.world.playerInfo().position
  local b = blades(t)
  t.eq(b.max, 5, "max_five_blades")
  t.eq(b.count, 4, "count_restored_from_item")
  t.require(t.waitUntil(function() return blades(t).count == 5 end, 200, "fifth_blade"), "blade_respawned_within_interval")
  t.wait(200)
  t.eq(blades(t).count, 5, "count_caps_at_five")

  -- 1. a swing that hits: nothing is launched
  local near = spawnTarget(t, {pp[1] + 2.5, pp[2] + 1})
  local hp0 = hp(t, near)
  tap(t, t.world.position(near))
  t.wait(70)
  local swing = hp0 - hp(t, near)
  t.gt(swing, 0, "close_swing_hit")
  b = blades(t)
  t.eq(b.launches, 0, "hit_swing_launches_nothing")
  t.eq(b.count, 5, "hit_swing_keeps_blades")
  t.world.remove(near)
  t.wait(40)      -- lets the combo window pass: the next tap is step 1 again

  -- 2. a missed swing with an enemy near the cursor: one blade, 50% of the swing
  local far = spawnTarget(t, {pp[1] + 12, pp[2] + 1})
  hp0 = hp(t, far)
  tap(t, t.world.position(far))
  t.wait(8)
  t.eq(blades(t).launches, 0, "not_launched_before_the_swing_missed")
  t.require(t.waitUntil(function() return blades(t).launches == 1 end, 60, "launch"), "missed_swing_launched_a_blade")
  t.eq(blades(t).count, 4, "one_blade_spent")
  t.wait(50)
  local dealt = hp0 - hp(t, far)
  t.metric("blade_damage", dealt)
  t.metric("swing_damage", swing)
  t.near(dealt, swing * 0.5, swing * 0.05 + 0.05, "blade_deals_half_the_swing")
  local s = weaponState(t)
  t.eq(s.lastAttack.kind, "trait", "blade_is_a_trait_attack")
  t.near(s.energy, 2.5 + 1.25, 0.05, "swing_hit_then_blade_hit_energy")
  t.eq(blades(t).launches, 1, "exactly_one_blade_per_missed_swing")

  -- 3. a wall between player and target stops the blade (it is spent, nothing is hit)
  local floorY = t.world.floor()
  t.world.fillRect({math.floor(pp[1]) + 5, floorY, math.floor(pp[1]) + 7, floorY + 30}, "foreground", "dirt")
  t.wait(40)
  hp0 = hp(t, far)
  tap(t, t.world.position(far))
  t.require(t.waitUntil(function() return blades(t).launches == 2 end, 60, "launch2"), "blade_launched_at_the_wall")
  t.wait(60)
  t.near(hp(t, far), hp0, 0.001, "wall_stops_the_blade")
  local stuck = t.world.entities({pp[1] + 7, pp[2] - 6, pp[1] + 30, pp[2] + 12}, {"projectile"})
  t.eq(#stuck, 0, "no_blade_behind_the_wall")

  -- 4. a miss with nothing near the cursor launches nothing
  tap(t, {pp[1] - 12, pp[2] + 4})
  t.wait(60)
  t.eq(blades(t).launches, 2, "no_enemy_near_cursor_no_launch")
end
