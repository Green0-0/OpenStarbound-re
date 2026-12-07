--! tier: client
--! tags: combat, reweapon, traits, legendary, visual
--! description: Screenshots of legend_living_staff on re_ref_staff: staff hovering by the player with empty hands, flying to an enemy, charging at casting range (orb at its head, half and full), the cast, and the staff back in the hand for the secondary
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

  c.equip({ name = "re_ref_staff", count = 1, parameters = {
    reTraits = { { id = "legend_living_staff", source = "bound" } }, reEnergy = 120 } })
  t.wait(40)
  local st = message(t, "re.livingStaff")
  t.check(st ~= nil and st.mode == "idle" and st.held == false, "staff_idle_out_of_hand", st and st.mode)
  c.screenshot("staff_hovering_idle", { settle = 2 })
  t.wait(40)
  c.screenshot("staff_hovering_idle_bob", { settle = 1 })

  local id = t.world.spawnMonster("poptop", { p[1] + 13, p[2] }, { level = 1, aggressive = false })
  t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
  t.world.applyStatusEffect(id, "stun", 300)
  t.require(t.waitUntil(function()
    local s = message(t, "re.livingStaff")
    return s ~= nil and s.target ~= nil
  end, 180, "target"), "staff_found_the_enemy")
  t.wait(6)
  c.screenshot("staff_flying_to_enemy", { settle = 0 })
  t.require(t.waitUntil(function()
    local s = message(t, "re.weaponState")
    return s ~= nil and s.state == "charging"
  end, 180, "charging"), "staff_charges_by_itself")
  -- the player walks while it charges
  c.move("left", 20)
  c.screenshot("staff_charging_half_player_walking", { settle = 0 })
  t.require(t.waitUntil(function()
    local s = message(t, "re.weaponState")
    return s ~= nil and s.state == "charged"
  end, 120, "cast"), "staff_casts_by_itself")
  c.screenshot("staff_cast", { settle = 0 })
  t.wait(4)
  c.screenshot("staff_bolts_in_flight", { settle = 0 })
  t.require(t.waitUntil(function()
    local s = message(t, "re.weaponState")
    return s ~= nil and s.state == "charging" and (s.charge or 0) > 0.9
  end, 200, "second_charge"), "staff_charges_again")
  c.screenshot("staff_charge_nearly_full", { settle = 0 })

  -- right click: the staff is back in the hand and the player casts the secondary
  local q = c.position()
  c.aimAt({ q[1] + 6, q[2] + 1 })
  c.mouseDown("right") t.wait(3) c.mouseUp("right")
  local held = t.waitUntil(function()
    local s = message(t, "re.livingStaff")
    return s ~= nil and s.held == true
  end, 90, "held")
  t.check(held, "staff_back_in_hand_for_secondary")
  c.screenshot("staff_secondary_in_hand", { settle = 0 })
  t.wait(50)
  st = message(t, "re.livingStaff")
  t.check(st ~= nil and st.held == false, "staff_flies_off_again", st and st.mode)
  c.screenshot("staff_released_again", { settle = 1 })
end
