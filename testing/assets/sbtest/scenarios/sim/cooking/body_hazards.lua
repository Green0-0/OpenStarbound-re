--! tier: sim
--! tags: cooking, hazards, status
--! description: Food hazard resistance (cook hazardscale.lua patched into FU weather effects): env_heat 50 halves ffbiomeheat2 health drain; en_techcost wraps techs; written by R2b, not run by the author
--! timeout: 4000
--! player: true
--! profiles: fu

-- Expected:
--  1. without food, ffbiomeheat2 (FU) drains D health in 5 s (D > 0, no heat immunity on a fresh character)
--  2. with env_heat 50 (stat cookHazard_heat 0.5) the same 5 s drain is D/2 (+-15%)
--  3. env_liquid_lava 50 (hook): the first melting tick in lava is 15 instead of 30 (checked through the
--     self damage of the "melting" effect applied directly), times (1 - fireResistance): the "fire"
--     damage kind also goes through the player's FU elemental resistance, and FU's melting.lua already
--     multiplies its damage by (1 - fireResistance) itself: expected 15 x (1 - fireResistance)^2

scenario = {
  -- not an arena: FU weather effects expire themselves when world.type() is "unknown" (blank arena template)
  world = { type = "planet", planetType = "garden", size = "small", seed = 1234, noMonsters = true },
  player = { species = "human", mode = "survival" }
}

local function ask(t, msg, ...)
  local p = world.sendEntityMessage(t.world.playerId(), msg, ...)
  for _ = 1, 5 do if p:finished() then break end t.wait(1) end
  t.require(p:finished() and p:succeeded(), "player_answers_" .. msg, p:error())
  return p:result()
end

local function eat(t, buffs, name)
  ask(t, "cook.clearQueue")
  t.wait(2)
  if not buffs then t.wait(45) return end
  local info = ask(t, "cook.queueInfo")
  ask(t, "cook.eat", { name = "cook_food", count = 1, parameters = { cookFood = {
    recipe = "sbtest", uid = "sbtest/" .. name, name = name, tier = 4, fill = info.maxFood, effectiveness = 1,
    color = "#40a0ff", buffs = buffs } } })
  t.wait(45)
end

local function drain(t, pid, effect, seconds)
  local h0 = t.world.health(pid)[1]
  t.world.applyStatusEffect(pid, effect, seconds + 1)
  t.waitSeconds(seconds)
  local d = h0 - t.world.health(pid)[1]
  t.waitSeconds(2)
  return d
end

function scenario.run(t)
  t.wait(20)
  local pid = t.world.playerId()
  t.require(pid ~= nil, "player_exists")
  -- on a generated planet the player needs a moment to be placed and settle: the first run's heat effect
  -- drained nothing while the same effect drained normally 8 s later
  t.waitUntil(function() local i = t.world.playerInfo() return i and i.inWorld and i.onGround end, 60 * 30)
  t.waitSeconds(5)
  eat(t, nil, "none")
  -- FU's weather base drains nothing on its first application to a fresh character (observed: 0, then 9.45
  -- for the identical second run): warm it up once before measuring the baseline.
  drain(t, pid, "ffbiomeheat2", 3)
  local d0 = drain(t, pid, "ffbiomeheat2", 5)
  t.metric("heat_drain_base", d0)
  t.require(d0 > 0, "heat_hazard_drains", d0)
  eat(t, {{ id = "env_heat", value = 50 }}, "Heat")
  t.near(t.world.stat(pid, "cookHazard_heat"), 0.5, 0.01, "hazard_stat_from_queue")
  local d1 = drain(t, pid, "ffbiomeheat2", 5)
  t.metric("heat_drain_food", d1)
  t.near(d1 / math.max(d0, 1e-3), 0.5, 0.15, "heat_drain_halved")

  eat(t, {{ id = "env_liquid_lava", value = 50 }}, "Lava")
  local h0 = t.world.health(pid)[1]
  t.world.applyStatusEffect(pid, "melting", 0.5)
  t.wait(3)
  local fire = t.world.stat(pid, "fireResistance")
  t.metric("fire_resistance", fire)
  t.near(h0 - t.world.health(pid)[1], 15 * (1 - fire) ^ 2, 1, "melting_first_tick_halved")
end
