--! tier: sim
--! tags: cooking, defense, status
--! description: Body-side food hooks (cook bodyhooks.lua): conditional defense, DoT reduction, hit cap, Second Wind, barrier refill, regen; written by R2b, not run by the author
--! timeout: 12000
--! player: true

-- Expected (doc/cooking-overhaul/runtime.md "Body hooks"), each food fills the whole gauge so totals = values:
--  1. def_fullhp 100: a 20 IgnoresDef hit from a monster at full health loses 10 health
--  2. def_dot 50: 20 self damage (source = the player, like status-effect DoTs) loses 10
--  3. def_hitcap: a hit of 80% max health loses only 35% max health
--  4. sus_secondwind: a lethal hit leaves the player alive with 1 + 30% max health; a second one 1 s later kills
--     (checked last, the player is removed on death)
--  5. shd_barrier 20: damageAbsorption reaches 20% max health 8-10 s after the last damage, not before
--  6. sus_regen 24 (the food cap is 25%/min; the queue clamps above it): +0.4% max health per second
-- Every hit waits 1.2 s first: player_primary.lua ignores all non-fall damage for hitInvulnerabilityTime (1 s)
-- after a hit above 10% max health, which is vanilla behaviour, not the food.

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 },
  player = { species = "human", mode = "survival" }
}

local function ask(t, msg, ...)
  local p = world.sendEntityMessage(t.world.playerId(), msg, ...)
  for _ = 1, 5 do if p:finished() then break end t.wait(1) end
  t.require(p:finished() and p:succeeded(), "player_answers_" .. msg, p:error())
  return p:result()
end

local function hit(t, pid, amount, kind, source)
  t.waitSeconds(1.2)
  local h0 = t.world.health(pid)[1]
  t.world.damage(pid, amount, "IgnoresDef", kind or "default", source)
  return h0 - t.world.health(pid)[1]
end

local function eat(t, buffs, name)
  ask(t, "cook.clearQueue")
  t.wait(2)
  local info = ask(t, "cook.queueInfo")
  ask(t, "cook.eat", { name = "cook_food", count = 1, parameters = { cookFood = {
    recipe = "sbtest", uid = "sbtest/" .. name, name = name, tier = 4, fill = info.maxFood, effectiveness = 1,
    color = "#40a0ff", buffs = buffs } } })
  -- wait until the body hooks actually hold every buff (queue recompute + cookTotals + body refresh),
  -- instead of a fixed delay: the queue's network budget may delay cookTotals
  local body
  local ready = t.waitUntil(function()
    body = ask(t, "cook.bodyInfo")
    for _, b in ipairs(buffs) do
      if not (type(body.totals) == "table" and type(body.totals[b.id]) == "number") then return false end
    end
    return true
  end, 120, "body_hooks_see_" .. name)   -- iterations (each asks the player: a few ticks)
  t.check(ready, "body_hooks_see_" .. name)
  for _, b in ipairs(buffs) do
    t.metric("total_" .. b.id, body and type(body.totals) == "table" and body.totals[b.id] or -1)
  end
  t.wait(5)
end

function scenario.run(t)
  t.wait(20)
  local pid = t.world.playerId()
  t.require(pid ~= nil, "player_exists")
  local monster = t.world.spawnMonster("poptop", { 150, 40 }, { aggressive = false })
  t.require(monster ~= nil, "monster_spawned")
  local maxHp = t.world.health(pid)[2]
  t.metric("max_health", maxHp)

  -- 1. full-health defense
  eat(t, {{ id = "def_fullhp", value = 100 }}, "FullHp")
  t.near(hit(t, pid, 20, "default", monster), 10, 0.2, "fullhp_defense_halves_hit")
  -- not at full health any more: the next hit is not reduced
  t.near(hit(t, pid, 20, "default", monster), 20, 0.2, "fullhp_defense_only_at_full")

  -- 2. DoT reduction (self damage)
  eat(t, {{ id = "def_dot", value = 50 }}, "Dot")
  -- "default" kind: a typed kind (poison...) would also apply the player's FU elemental resistance
  t.near(hit(t, pid, 20, "default", pid), 10, 0.2, "dot_halved")

  -- 6. regen 24%/min
  eat(t, {{ id = "sus_regen", value = 24 }}, "Regen")
  t.metric("healing_bonus", t.world.stat(pid, "healingBonus"))
  t.metric("health_regen_stat", t.world.stat(pid, "healthRegen"))
  local h0 = t.world.health(pid)[1]
  t.waitSeconds(5)
  t.near(t.world.health(pid)[1] - h0, 0.02 * maxHp, 0.005 * maxHp, "regen_24_percent_per_minute")
  -- top up for the next checks; bounded (100 s worst case at 0.6 %/s) so a slow regen cannot hang the run
  t.waitUntil(function() return t.world.health(pid)[1] >= maxHp - 0.01 end, 60 * 100, "regen_tops_up")

  -- 3. hit cap
  eat(t, {{ id = "def_hitcap", value = 1 }}, "HitCap")
  t.near(hit(t, pid, 0.8 * maxHp, "default", monster), 0.35 * maxHp, 0.5, "hitcap_35_percent")

  -- 5. barrier
  eat(t, {{ id = "shd_barrier", value = 20 }}, "Barrier")
  hit(t, pid, 1, "default", monster)
  t.waitSeconds(5)
  t.lt(t.world.resource(pid, "damageAbsorption"), 0.01, "barrier_waits_8s")
  t.waitSeconds(5)
  t.near(t.world.resource(pid, "damageAbsorption"), 0.2 * maxHp, 0.5, "barrier_full_after_8s")

  -- 4. second wind (last: ends with the player's death)
  eat(t, {{ id = "sus_secondwind", value = 1 }}, "SecondWind")
  hit(t, pid, 10 * maxHp, "default", monster)
  t.wait(2)
  local info = t.world.playerInfo()
  t.check(info and not info.dead, "second_wind_survives")
  if info and not info.dead then
    t.near(info.health, 1 + 0.3 * maxHp, 0.6, "second_wind_heals_30_percent")
    hit(t, pid, 10 * maxHp, "default", monster)
    t.wait(5)
    t.check(t.world.playerInfo() == nil or t.world.playerInfo().dead, "second_wind_cooldown_300s")
  end
end
