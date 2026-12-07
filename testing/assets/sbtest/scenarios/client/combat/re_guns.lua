--! tier: client
--! tags: combat, reweapon, guns, visual
--! description: Screenshots of the four test guns firing, ammo pickups on the ground and mid-magnet, and every gun secondary (Ricochet Mark, Overclock + vent, Blast Jump, Magnetic Recall)
--! timeout: 4800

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

local function weaponState(t) return message(t, "re.weaponState") end
local function refill(t, energy, ammo) return message(t, "re.refill", energy, ammo) end

local function equip(t, c, name)
  c.equip({ name = name, count = 1, parameters = jobject() })
  t.wait(30)
  local item = player.primaryHandItem()
  t.check(item ~= nil and item.name == name, name .. "_in_hand", item and item.name)
  local s = weaponState(t)
  t.check(s ~= nil, name .. "_state_message")
  return s
end

local function pickups()
  local out = {}
  for _, id in ipairs(world.entityQuery({ 0, 400 }, { 240, 600 }, { includedTypes = { "projectile" } })) do
    if world.entityName(id) == "re_ammopickup" then out[#out + 1] = id end
  end
  return out
end

local function pickupState(t, id)
  if not world.entityExists(id) then return nil end
  local promise = world.sendEntityMessage(id, "re.pickupInfo")
  if promise:finished() and promise:succeeded() then return promise:result().state end
  return nil
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()
  c.closeWindows()

  -- two pinned targets: one 9 blocks away (outside the 6 block pickup magnet radius), one behind it
  local pinned = { level = 1, aggressive = false, movementSettings = { walkSpeed = 0, runSpeed = 0 } }
  local a = t.world.spawnMonster("poptop", { p[1] + 9, p[2] }, pinned)
  local b = t.world.spawnMonster("poptop", { p[1] + 14, p[2] }, pinned)
  t.require(type(a) == "number" and type(b) == "number", "monsters_spawned")
  t.require(t.waitUntil(function() return world.entityExists(a) and world.entityExists(b) end, 120, "monsters_visible_on_client"), "monsters_replicated")
  t.wait(40)
  local function aimAt(id, fallback)
    c.aimAt(world.entityExists(id) and world.entityPosition(id) or fallback)
  end

  -- ------------------------------------------------------------ pistol
  equip(t, c, "re_test_pistol")
  aimAt(a, { p[1] + 9, p[2] })
  t.wait(5)
  c.screenshot("pistol_idle_gauges", { settle = 3 })
  c.mouseDown("left")
  t.wait(2)
  c.screenshot("pistol_mid_shot", { settle = 1 })
  c.mouseUp("left")
  t.wait(10)
  -- two more clicks: recoil recovery, more pickups
  for _ = 1, 2 do
    c.mouseDown("left") t.wait(2) c.mouseUp("left")
    t.wait(24)
  end
  t.wait(70)
  local s = weaponState(t)
  t.check(s and s.attackCount == 3, "pistol_fired_three", s and s.attackCount)
  t.check(s and s.energy > 0, "pistol_hits_gave_energy", s and s.energy)
  t.check(#pickups() >= 1, "pickups_rest_outside_magnet_radius", #pickups())
  c.screenshot("pickups_on_ground", { settle = 2 })

  -- walk toward them: screenshot as soon as one is flying in
  c.holdBind("PlayerRight")
  local flying = false
  for _ = 1, 240 do
    t.wait(1)
    for _, id in ipairs(pickups()) do
      if pickupState(t, id) == "magnet" then flying = true end
    end
    if flying then break end
  end
  c.releaseBind("PlayerRight")
  t.check(flying, "pickup_magnetized_when_close")
  t.wait(4)
  c.screenshot("pickup_mid_magnet", { settle = 1 })
  -- the pickups scatter randomly: keep walking until every one has been collected
  c.holdBind("PlayerRight")
  for _ = 1, 150 do
    t.wait(1)
    if #pickups() == 0 then break end
  end
  c.releaseBind("PlayerRight")
  t.wait(30)
  s = weaponState(t)
  t.check(s and s.ammo == 8, "pickups_restored_ammo", s and s.ammo)
  c.screenshot("pistol_after_pickups", { settle = 2 })

  -- Ricochet Mark: tag the near target, then shoot it
  refill(t, 60, 8)
  aimAt(a, { p[1] + 9, p[2] })
  t.wait(4)
  c.mouseDown("right") t.wait(2) c.mouseUp("right")
  t.wait(20)
  c.screenshot("pistol_ricochet_mark", { settle = 1 })
  s = weaponState(t)
  t.check(s and math.abs(s.energy - 30) < 0.5, "mark_spent_30", s and s.energy)
  aimAt(a, { p[1] + 9, p[2] })
  c.mouseDown("left")
  t.wait(4)
  c.screenshot("pistol_ricochet_shot", { settle = 1 })
  c.mouseUp("left")
  t.wait(60)

  -- ------------------------------------------------------------ assault rifle
  equip(t, c, "re_test_assaultrifle")
  aimAt(a, { p[1] + 9, p[2] })
  t.wait(5)
  c.mouseDown("left")
  t.wait(26)
  c.screenshot("rifle_auto_fire", { settle = 1 })
  t.wait(20)
  c.mouseUp("left")
  t.wait(20)
  s = weaponState(t)
  t.check(s and s.attackCount >= 6, "rifle_auto_fired", s and s.attackCount)
  c.screenshot("rifle_ammo_rows", { settle = 2 })
  refill(t, 100, 30)
  c.mouseDown("right") t.wait(2) c.mouseUp("right")
  t.wait(6)
  c.screenshot("rifle_overclock_prime", { settle = 1 })
  t.wait(14)
  aimAt(a, { p[1] + 9, p[2] })
  c.mouseDown("left")
  t.wait(30)
  c.screenshot("rifle_overclock_fire", { settle = 1 })
  c.mouseUp("left")
  s = weaponState(t)
  t.check(s and math.abs(s.energy - 50) < 0.5, "overclock_spent_50_and_hits_gave_none", s and s.energy)
  t.wait(60 * 4 - 30)
  c.screenshot("rifle_vent", { settle = 1 })
  t.wait(80)

  -- ------------------------------------------------------------ shotgun
  equip(t, c, "re_test_shotgun")
  local sp = c.position()
  aimAt(a, { sp[1] + 5, sp[2] })
  t.wait(5)
  c.mouseDown("left")
  t.wait(2)
  c.screenshot("shotgun_mid_shot", { settle = 1 })
  c.mouseUp("left")
  t.wait(50)
  refill(t, 70, 6)
  -- Blast Jump: aim at the ground under the feet
  c.aimAt({ sp[1] + 0.5, sp[2] - 6 })
  t.wait(4)
  c.mouseDown("right")
  t.wait(2)
  c.screenshot("shotgun_blast_jump_start", { settle = 1 })
  c.mouseUp("right")
  t.wait(12)
  c.screenshot("shotgun_blast_jump_air", { settle = 1 })
  local top = c.position()[2]
  t.check(top - sp[2] > 3, "blast_jump_lifted_player", top - sp[2])
  t.require(c.waitGrounded(300), "landed_after_blast_jump")
  t.wait(10)
  -- forward blast at an enemy in the cone
  aimAt(a, { sp[1] + 5, sp[2] })
  t.wait(4)
  c.mouseDown("right")
  t.wait(3)
  c.screenshot("shotgun_blast_forward", { settle = 1 })
  c.mouseUp("right")
  t.require(c.waitGrounded(300), "landed_after_forward_blast")
  t.wait(30)

  -- ------------------------------------------------------------ sniper rifle
  equip(t, c, "re_test_sniperrifle")
  sp = c.position()
  aimAt(a, { sp[1] + 8, sp[2] })
  t.wait(5)
  c.mouseDown("left")
  t.wait(2)
  c.screenshot("sniper_mid_shot", { settle = 1 })
  c.mouseUp("left")
  t.wait(90)
  -- walk away from the pickups, then recall them
  c.move("left", 50)
  t.wait(20)
  local n = #pickups()
  refill(t, 60, 1)
  c.mouseDown("right") t.wait(2) c.mouseUp("right")
  t.wait(6)
  c.screenshot("sniper_recall_ring", { settle = 1 })
  t.wait(120)
  s = weaponState(t)
  t.check(n == 0 or (s and s.ammo > 1), "recall_brought_pickups", s and s.ammo)
  c.aimAt(nil)
  c.screenshot("guns_end", { settle = 5 })
end
