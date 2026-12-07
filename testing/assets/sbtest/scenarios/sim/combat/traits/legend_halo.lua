--! tier: sim
--! tags: combat, item, projectile, reweapon, traits, legendary
--! description: legend_gun_halo: energy limit x5, a trigger pull spends one round and fires five bullets from above the head at 25% damage each (125% in total, one pull's energy when all hit), the secondary fires its three shots once for the normal cost
--! timeout: 2400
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

-- Holds `which` for `ticks` ticks and returns the distinct re_refbullet projectiles seen
-- during the next `watch` ticks: id -> first seen position.
local function fireAndCount(t, which, ticks, aim, watch, pp)
  local seen, n = {}, 0
  t.world.playerFire(which, ticks, aim)
  for _ = 1, watch do
    t.wait(1)
    for _, id in ipairs(t.world.entities({pp[1] - 8, pp[2] - 6, pp[1] + 40, pp[2] + 14}, {"projectile"})) do
      -- world.entityTypeName knows no projectiles: bullets are the fast ones (ammo pickups are slow)
      if not seen[id] then
        local v = t.world.velocity(id)
        if v and math.abs(v[1]) + math.abs(v[2]) > 60 then
          seen[id] = t.world.position(id)
          n = n + 1
        end
      end
    end
  end
  return n, seen
end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 20, sp[2]})
  t.wait(10)

  -- reference numbers without the trait
  t.require(t.world.playerEquip("primary", "re_ref_gun"), "plain_gun_equipped")
  t.wait(20)
  local plain = weaponState(t)
  local pp = t.world.playerInfo().position
  local target = spawnTarget(t, {pp[1] + 8, pp[2] + 1})
  local aim = t.world.position(target)
  t.world.playerAim(aim)
  t.wait(3)
  local hp0 = hp(t, target)
  local n = fireAndCount(t, "primary", 2, aim, 20, pp)
  t.eq(n, 1, "plain_gun_one_bullet")
  local single = hp0 - hp(t, target)
  t.gt(single, 0, "plain_bullet_hit")
  t.wait(150)     -- the ammo pickup comes back

  local s = equip(t, "re_ref_gun", "legend_gun_halo")
  t.near(s.energyMax, plain.energyMax * 5, 0.01, "energy_limit_x5")
  t.eq(s.ammoMax, plain.ammoMax, "ammo_limit_unchanged")
  t.near(s.secondaryCost, plain.secondaryCost, 0.01, "secondary_cost_unchanged")
  local ammo0 = s.ammo

  -- one trigger pull (the first bullet knocked the target back: aim again)
  aim = t.world.position(target)
  t.world.playerAim(aim)
  t.wait(3)
  hp0 = hp(t, target)
  local seen
  n, seen = fireAndCount(t, "primary", 2, aim, 20, pp)
  t.eq(n, 5, "five_bullets_per_trigger_pull")
  local above = 0
  for _, pos in pairs(seen) do
    if pos[2] > pp[2] + 1.5 then above = above + 1 end
  end
  t.eq(above, 5, "bullets_start_above_the_head")
  s = weaponState(t)
  t.eq(s.ammo, ammo0 - 1, "one_round_per_pull")
  t.eq(s.attackCount, 1, "one_attack_instance")
  local total = hp0 - hp(t, target)
  t.metric("halo_pull_damage", total)
  t.metric("plain_bullet_damage", single)
  t.near(total, single * 1.25, single * 0.03 + 0.02, "five_hits_at_25_percent_each")
  t.near(s.energy, 5 * 0.4, 0.02, "five_hits_pay_one_pull_of_energy")
  t.wait(150)
  t.between(weaponState(t).ammo, ammo0 - 1, ammo0, "at_most_one_round_returns_per_pull")

  -- the secondary: fired once (3 shots), by one copy, for the normal cost
  s = message(t, "re.refill")
  t.near(s.energy, s.energyMax, 0.01, "refilled_to_the_x5_limit")
  local e0 = s.energy
  local count0 = s.attackCount
  aim = t.world.position(target)
  t.world.playerAim(aim)
  t.wait(3)
  n, seen = fireAndCount(t, "alt", 3, aim, 40, pp)
  t.eq(n, 3, "secondary_fires_its_three_shots_once")
  s = weaponState(t)
  t.eq(s.attackCount, count0 + 1, "one_secondary_use")
  t.near(e0 - s.energy, plain.secondaryCost, 0.01, "secondary_spent_its_cost_once")
  -- one copy: the three shots start within a small patch (the ring turns a little between them)
  local minX, maxX = math.huge, -math.huge
  for _, pos in pairs(seen) do
    minX, maxX = math.min(minX, pos[1]), math.max(maxX, pos[1])
  end
  t.lt(maxX - minX, 5.0, "secondary_shots_come_from_one_copy")
end
