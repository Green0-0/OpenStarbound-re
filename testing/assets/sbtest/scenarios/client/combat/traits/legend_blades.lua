--! tier: client
--! tags: combat, reweapon, traits, legendary, visual
--! description: Screenshots of legend_orbiting_blades on re_ref_sword: blades forming, the full ring around the player, a blade in flight after a missed swing and its circular swing at the target
--! timeout: 3600

scenario = {
  world = { type = "arena" }
}

local function message(t, name, ...)
  local promise = world.sendEntityMessage(player.id(), name, ...)
  for _ = 1, 10 do
    if promise:finished() then break end
    t.wait(1)
  end
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()
  c.closeWindows()

  c.equip({ name = "re_ref_sword", count = 1, parameters = {
    reTraits = { { id = "legend_orbiting_blades", source = "bound" } }, reLegendBlades = 3 } })
  t.wait(12)
  c.aimAt({ p[1] + 10, p[2] + 1 })
  c.screenshot("blades_three_forming", { settle = 1 })
  local b = message(t, "re.legendBlades")
  t.check(b ~= nil and b.count == 3, "blades_restored", b and b.count)
  t.require(t.waitUntil(function()
    local s = message(t, "re.legendBlades")
    return s ~= nil and s.count == 5
  end, 400, "five_blades"), "ring_filled")
  t.wait(8)
  c.screenshot("blades_fifth_forming", { settle = 1 })
  t.wait(40)
  c.screenshot("blades_full_ring", { settle = 2 })
  t.wait(22)
  c.screenshot("blades_full_ring_quarter_turn_later", { settle = 1 })

  -- an enemy out of sword reach: the swing misses, a blade flies out and swings there
  local id = t.world.spawnMonster("poptop", { p[1] + 11, p[2] }, { level = 1, aggressive = false })
  t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
  t.require(t.waitUntil(function() return world.entityExists(id) end, 120, "monster_visible_on_client"), "monster_replicated")
  t.world.applyStatusEffect(id, "stun", 300)
  t.wait(20)
  c.aimAt(world.entityPosition(id))
  t.wait(5)
  c.mouseDown("left") t.wait(3) c.mouseUp("left")
  t.wait(9)
  c.screenshot("blades_swing_misses", { settle = 1 })
  local launched = t.waitUntil(function()
    local s = message(t, "re.legendBlades")
    return s ~= nil and s.launches >= 1
  end, 60, "launch")
  t.check(launched, "blade_launched")
  t.wait(3)
  c.screenshot("blade_in_flight", { settle = 1 })
  t.wait(7)
  c.screenshot("blade_circular_swing_start", { settle = 1 })
  t.wait(6)
  c.screenshot("blade_circular_swing_mid", { settle = 1 })
  t.wait(40)
  c.screenshot("blades_four_left", { settle = 1 })
end
