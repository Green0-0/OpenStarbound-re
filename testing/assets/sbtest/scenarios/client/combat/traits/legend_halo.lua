--! tier: client
--! tags: combat, reweapon, traits, legendary, visual
--! description: Screenshots of legend_gun_halo on re_ref_gun: empty hands with five copies circling above the head, all five firing with muzzle flashes (aiming right and left), the x5 energy gauge and the secondary fired by one copy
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

  c.equip({ name = "re_ref_gun", count = 1, parameters = { reTraits = { { id = "legend_gun_halo", source = "bound" } } } })
  t.wait(30)
  local s = message(t, "re.weaponState")
  t.check(s ~= nil and s.energyMax == 400, "energy_limit_x5", s and s.energyMax)

  local id = t.world.spawnMonster("poptop", { p[1] + 9, p[2] }, { level = 1, aggressive = false })
  t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
  t.require(t.waitUntil(function() return world.entityExists(id) end, 120, "monster_visible_on_client"), "monster_replicated")
  t.world.applyStatusEffect(id, "stun", 300)
  c.aimAt(world.entityPosition(id))
  t.wait(10)
  c.screenshot("halo_idle_aiming_right", { settle = 2 })
  t.wait(25)
  c.screenshot("halo_idle_later", { settle = 1 })

  c.mouseDown("left")
  t.wait(2)
  c.screenshot("halo_five_muzzle_flashes", { settle = 0 })
  t.wait(2)
  c.screenshot("halo_five_bullets_in_flight", { settle = 0 })
  t.wait(40)
  c.mouseUp("left")
  t.wait(20)
  s = message(t, "re.weaponState")
  t.check(s ~= nil and s.ammo < 8, "halo_fired", s and s.ammo)
  c.screenshot("halo_gauges_after_shots", { settle = 1 })

  -- aiming left: the copies flip instead of hanging upside down
  c.aimAt({ p[1] - 9, p[2] + 2 })
  t.wait(10)
  c.mouseDown("left")
  t.wait(2)
  c.screenshot("halo_firing_left", { settle = 0 })
  c.mouseUp("left")
  t.wait(40)

  -- secondary: one copy fires the burst
  message(t, "re.refill")
  c.aimAt(world.entityPosition(id) or { p[1] + 9, p[2] })
  t.wait(10)
  c.mouseDown("right") t.wait(3) c.mouseUp("right")
  t.wait(2)
  c.screenshot("halo_secondary_one_copy", { settle = 0 })
  t.wait(60)
  s = message(t, "re.weaponState")
  t.check(s ~= nil and s.energy < s.energyMax, "secondary_spent_energy", s and s.energy)
  c.aimAt(nil)
  c.screenshot("halo_after", { settle = 5 })
end
