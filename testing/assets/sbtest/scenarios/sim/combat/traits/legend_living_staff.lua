--! tier: sim
--! tags: combat, item, projectile, reweapon, traits, legendary
--! description: legend_living_staff: with an enemy in range and no input the staff flies out, charges and damages it by itself while the player walks freely; left click fires nothing; right click still casts the secondary; nothing fires at an enemy behind a wall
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

local function staff(t) return message(t, "re.livingStaff") end

function scenario.run(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({sp[1] - 20, sp[2]})
  t.wait(10)
  local s = equip(t, "re_ref_staff", "legend_living_staff")
  local pp = t.world.playerInfo().position

  -- idle: out of the hand, hovering near the holder, nothing happens
  t.wait(60)
  local st = staff(t)
  t.eq(st.mode, "idle", "idle_without_enemies")
  t.check(st.held == false, "staff_not_in_hand")
  t.lt(math.abs(st.position[1] - pp[1]) + math.abs(st.position[2] - pp[2]), 6, "hovers_near_the_holder")
  t.eq(weaponState(t).attackCount, 0, "no_cast_without_enemies")

  -- left click alone does nothing
  t.world.playerFire("primary", 80, {pp[1] + 10, pp[2]})
  t.wait(100)
  t.eq(weaponState(t).attackCount, 0, "left_click_does_not_cast")

  -- an enemy 12 blocks away, no input: the staff deals with it while the player walks
  local target = spawnTarget(t, {pp[1] + 12, pp[2] + 1})
  local hp0 = hp(t, target)
  local sawCharging, movedWhileCharging, x0 = false, false, nil
  local damaged = false
  for _ = 1, 360 do
    t.wait(1)
    local ws = weaponState(t)
    if ws.state == "charging" then
      local x = t.world.playerInfo().position[1]
      if not sawCharging then
        sawCharging, x0 = true, x
        t.world.playerControl({ left = true }, 25)     -- walk away while it charges
      elseif math.abs(x - x0) > 1.5 then
        movedWhileCharging = true
      end
      t.check(ws.airFrozen ~= true, "never_air_frozen")
    end
    if hp(t, target) < hp0 - 0.01 then
      damaged = true
      break
    end
  end
  t.check(sawCharging, "staff_charged_by_itself")
  t.check(movedWhileCharging, "player_walks_while_the_staff_charges")
  t.require(damaged, "staff_damaged_the_enemy_by_itself")
  t.wait(12)      -- the hit notification reaches the weapon a few ticks after the damage
  s = weaponState(t)
  t.eq(s.lastAttack.kind, "charged", "it_is_the_weapons_charged_cast")
  st = staff(t)
  t.eq(st.target, target, "staff_targets_the_enemy")
  local tp = t.world.position(target)
  local d = math.sqrt((st.position[1] - tp[1]) ^ 2 + (st.position[2] - tp[2]) ^ 2)
  t.between(d, 3.5, 9.5, "staff_holds_at_casting_range")
  t.gt(s.energy, 0, "its_hits_grant_energy")

  -- right click: the player casts the secondary (queued behind the staff's own cast if needed)
  s = message(t, "re.refill")
  local e0 = s.energy
  local here = t.world.playerInfo().position
  t.world.playerFire("alt", 4, {here[1] + 6, here[2]})
  local heldSeen = false
  local spent = t.waitUntil(function()
    if staff(t).held == true then heldSeen = true end
    return weaponState(t).energy <= e0 - s.secondaryCost + 0.01
  end, 90, "secondary")
  t.check(spent, "right_click_casts_the_secondary")
  t.check(heldSeen or staff(t).held == true, "staff_returns_to_the_hand_for_the_secondary")
  t.wait(60)
  t.check(staff(t).held == false, "staff_flies_off_again")

  -- a wall: an enemy behind it is never shot at
  t.world.remove(target)
  t.wait(60)
  here = t.world.playerInfo().position
  local floorY = t.world.floor()
  local wx = math.floor(here[1]) + 6
  t.world.fillRect({wx, floorY, wx + 2, floorY + 60}, "foreground", "dirt")
  local hidden = spawnTarget(t, {here[1] + 12, here[2] + 1})
  hp0 = hp(t, hidden)
  local count0 = weaponState(t).attackCount
  t.wait(300)
  t.near(hp(t, hidden), hp0, 0.001, "enemy_behind_wall_untouched")
  t.eq(weaponState(t).attackCount, count0, "nothing_fires_through_a_wall")
  t.lt(staff(t).position[1], wx + 0.5, "staff_did_not_pass_the_wall")
end
