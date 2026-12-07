--! tier: sim
--! tags: cooking, hunger, status
--! description: Food buff queue (cook queue.lua): cook.eat pushes foods, overflow trims the oldest, buffs scale with gauge share, drain comes off the oldest food
--! timeout: 6000
--! player: true

-- Expected (DESIGN 8.1, doc/cooking-overhaul/runtime.md "Queue"):
--  * half-gauge food with +100% health / +100% damage -> cookTotals 50 / 50, maxHealth x1.5, powerMultiplier x1.5
--  * force eating a full-gauge food pushes the first one out entirely (queue length 1)
--  * +100% defense on a full gauge -> reDamageTaken -0.5 (damage taken halved)
--  * after 60 s of survival-mode drain the oldest food lost ~3.5 food, the newest is intact,
--    and the food resource equals the queue sum.

scenario = {
  world = { type = "arena", size = {200, 100}, floor = 30 },
  player = { species = "human", mode = "survival" }
}

local function ask(t, msg, ...)
  local p = world.sendEntityMessage(t.world.playerId(), msg, ...)
  for _ = 1, 5 do
    if p:finished() then break end
    t.wait(1)
  end
  t.require(p:finished() and p:succeeded(), "player_answers_" .. msg, p:error())
  return p:result()
end

local function food(fill, buffs, name)
  return { name = "cook_food", count = 1, parameters = { cookFood = {
    recipe = "sbtest", uid = "sbtest/" .. name, name = name, tier = 4, fill = fill, effectiveness = 1,
    color = "#40a0ff", buffs = buffs } } }
end

function scenario.run(t)
  t.wait(20)
  local pid = t.world.playerId()
  t.require(pid ~= nil, "player_exists")
  local info = ask(t, "cook.queueInfo")
  t.require(info.active == true, "queue_script_active_on_player")
  local maxFood = info.maxFood
  t.gt(maxFood, 0, "player_has_food_gauge")
  t.metric("max_food", maxFood)
  ask(t, "cook.clearQueue")
  t.wait(2)

  local maxHealth0 = t.world.playerInfo().maxHealth
  local power0 = t.world.stat(pid, "powerMultiplier")

  -- 1. half gauge of +100% health / damage
  t.eq(ask(t, "cook.eat", food(maxFood / 2, {{id = "core_health", value = 100}, {id = "core_damage", value = 100}}, "Half")), true, "eat_accepted")
  t.wait(40)
  info = ask(t, "cook.queueInfo")
  t.eq(#info.queue, 1, "one_entry")
  t.near(t.world.resource(pid, "food"), maxFood / 2, 0.2, "food_is_queue_sum")
  t.near(info.totals.core_health or 0, 50, 0.5, "health_total_half_share")
  t.near(info.totals.core_damage or 0, 50, 0.5, "damage_total_half_share")
  t.near(t.world.playerInfo().maxHealth / maxHealth0, 1.5, 0.02, "max_health_x1_5")
  t.near(t.world.stat(pid, "powerMultiplier") / power0, 1.5, 0.02, "power_multiplier_x1_5")

  -- 2. force eat a full-gauge food: the first one is pushed out
  ask(t, "cook.eat", food(maxFood, {{id = "core_defense", value = 100}}, "Full"))
  t.wait(40)
  info = ask(t, "cook.queueInfo")
  t.eq(#info.queue, 1, "overflow_pushed_out_oldest")
  t.eq(info.queue[1].name, "Full", "newest_food_kept")
  t.check(info.totals.core_health == nil, "old_buffs_gone")
  t.near(info.totals.core_defense or 0, 100, 0.5, "defense_total_full_share")
  t.near(t.world.stat(pid, "reDamageTaken"), -0.5, 0.01, "defense_100_halves_damage_taken")
  t.near(t.world.playerInfo().maxHealth, maxHealth0, 0.5, "health_buff_removed")

  -- 3. drain comes off the oldest entry
  ask(t, "cook.clearQueue")
  ask(t, "cook.eat", food(maxFood / 2, {{id = "core_damage", value = 40}}, "Old"))
  ask(t, "cook.eat", food(maxFood / 2, {{id = "core_health", value = 40}}, "New"))
  t.wait(2)
  local f0 = t.world.resource(pid, "food")
  t.waitSeconds(60)
  local f1 = t.world.resource(pid, "food")
  info = ask(t, "cook.queueInfo")
  t.metric("drain_60s", f0 - f1)
  t.gt(f0 - f1, 0.5, "food_drains_in_survival")
  t.eq(#info.queue, 2, "both_entries_left")
  t.near(info.queue[1].amount, maxFood / 2 - (f0 - f1), 0.05, "oldest_entry_drained")
  t.near(info.queue[2].amount, maxFood / 2, 0.01, "newest_entry_untouched")
  local sum = info.queue[1].amount + info.queue[2].amount
  t.near(sum, f1, 0.05, "queue_sum_follows_resource")
  t.lt(info.totals.core_damage or 0, info.totals.core_health or 0, "drained_food_weighs_less")

  -- 4. step mode (needs buffs.config: mob_doublejump is S, threshold 0.25)
  ask(t, "cook.clearQueue")
  ask(t, "cook.eat", food(maxFood * 0.2, {{id = "mob_doublejump", value = 1}}, "Small"))
  t.wait(40)
  info = ask(t, "cook.queueInfo")
  t.check(info.totals.mob_doublejump == nil, "step_inactive_below_25pct")
  ask(t, "cook.eat", food(maxFood * 0.1, {{id = "mob_doublejump", value = 1}}, "Small2"))
  t.wait(40)
  info = ask(t, "cook.queueInfo")
  t.eq(info.totals.mob_doublejump, 1, "step_active_at_30pct")
end
