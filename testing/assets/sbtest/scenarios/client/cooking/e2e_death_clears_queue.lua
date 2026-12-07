--! tier: client
--! tags: cooking, e2e
--! description: Dying loses every food buff: after eating rolled foods the player dies (health 0), respawns on the ship, and then the queue holds no buff entries (only a plain grey entry for the refilled gauge), cookTotals is empty, the food resource is full and the stat modifiers are gone
--! timeout: 3600

-- Contract (DESIGN.md 7.2, orchestrator update): on death / revive the engine removes cookQueue and
-- cookTotals, clears the "cookFood" persistent effects and sends cook.reset; the vanilla revive refills
-- the food resource, so the queue then holds one plain buff-less entry.
-- Shot: death_after_respawn  the player on the ship after respawn, gauge one plain (grey) chunk.

require "/sbtest/fixtures/cook/cook_e2e.lua"

scenario = { world = { type = "arena" } }

function scenario.run(t)
  local c = t.client
  c.waitGrounded(300)
  CK.gen(t)
  local maxFood = status.resourceMax("food")
  world.sendEntityMessage(player.id(), "cook.clearQueue")
  t.wait(10)
  local power0 = status.stat("powerMultiplier")
  for i, f in ipairs({ { "forest", 4, 1 }, { "snow", 6, 2 } }) do
    world.sendEntityMessage(player.id(), "cook.eat", CK.foodItem((CK.food(t, f[1], f[2], f[3])), 1))
    t.wait(10)
  end
  t.wait(40)
  local before = status.statusProperty("cookQueue") or {}
  t.require(#before >= 1, "foods_in_queue_before_death")
  t.check(next(CK.totalsMap(status.statusProperty("cookTotals"))) ~= nil, "totals_before_death")
  local startWorld = c.player().world

  status.setResource("health", 0)
  t.waitUntil(function() return c.player().dead end, 300, "player_died")
  t.waitUntil(function() local p = c.player(); return not p.dead and p.world ~= startWorld and p.inWorld ~= false end, 60 * 60, "player_respawned")
  t.wait(120)

  local q = status.statusProperty("cookQueue") or {}
  local buffEntries = 0
  for _, e in ipairs(q) do if #(e.buffs or {}) > 0 then buffEntries = buffEntries + 1 end end
  t.eq(buffEntries, 0, "no_buff_entries_after_death")
  t.check(#q <= 1, "at_most_one_plain_entry", CK.json(q))
  t.eq(next(CK.totalsMap(status.statusProperty("cookTotals"))), nil, "cookTotals_empty_after_death")
  t.near(status.resource("food"), maxFood, maxFood * 0.02, "food_full_after_respawn")
  t.near(status.stat("powerMultiplier"), power0, 0.001, "food_stat_modifiers_gone")
  c.screenshot("death_after_respawn")
end
