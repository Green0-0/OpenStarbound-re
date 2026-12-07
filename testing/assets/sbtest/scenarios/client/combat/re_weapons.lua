--! tier: client
--! tags: combat, reweapon, visual
--! description: Screenshots of the three reference re-weapons mid-attack and of the charge bar / gauges (re-combat framework)
--! timeout: 3600

scenario = {
  world = { type = "arena" }
}

local function weaponState(t)
  local promise = world.sendEntityMessage(player.id(), "re.weaponState")
  for _ = 1, 10 do
    if promise:finished() then break end
    t.wait(1)
  end
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

local function equip(t, c, name)
  c.equip({ name = name, count = 1, parameters = jobject() })
  t.wait(30)
  local item = player.primaryHandItem()
  t.check(item ~= nil and item.name == name, name .. "_in_hand", item and item.name)
  local s = weaponState(t)
  t.check(s ~= nil, name .. "_state_message")
  return s
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()
  c.closeWindows()

  local id = t.world.spawnMonster("poptop", { p[1] + 4, p[2] }, { level = 1, aggressive = false })
  t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
  t.require(t.waitUntil(function() return world.entityExists(id) end, 120, "monster_visible_on_client"), "monster_replicated")
  t.world.applyStatusEffect(id, "stun", 300)
  local function aimAtMonster()
    local mpos = world.entityPosition(id)
    c.aimAt(mpos or { p[1] + 4, p[2] })
  end

  -- ------------------------------------------------------------ sword
  equip(t, c, "re_ref_sword")
  aimAtMonster()
  t.wait(5)
  c.screenshot("sword_idle_gauges", { settle = 5 })
  -- tap: basic attack; screenshot while the swoosh is out
  c.mouseDown("left") t.wait(3) c.mouseUp("left")
  t.wait(7)
  c.screenshot("sword_basic_mid_swing", { settle = 1 })
  t.wait(50)
  local s = weaponState(t)
  t.check(s and s.energy > 0, "sword_basic_hit_gave_energy", s and s.energy)

  -- hold: charge bar half way, then full, then the release
  aimAtMonster()
  c.mouseDown("left")
  t.wait(28)
  c.screenshot("charge_bar_half", { settle = 1 })
  t.wait(30)
  c.screenshot("charge_bar_full", { settle = 1 })
  c.mouseUp("left")
  t.wait(8)
  c.screenshot("sword_charged_mid_swing", { settle = 1 })
  t.wait(60)
  s = weaponState(t)
  t.check(s and s.lastAttack and s.lastAttack.kind == "charged", "sword_charged_attack_done", s and s.lastAttack and s.lastAttack.kind)

  -- ------------------------------------------------------------ staff
  equip(t, c, "re_ref_staff")
  aimAtMonster()
  c.mouseDown("left")
  t.wait(66)
  c.screenshot("staff_charged", { settle = 1 })
  c.mouseUp("left")
  t.wait(5)
  c.screenshot("staff_cast_mid", { settle = 1 })
  t.wait(60)
  s = weaponState(t)
  t.check(s and s.attackCount == 1, "staff_cast_once", s and s.attackCount)

  -- ------------------------------------------------------------ gun
  equip(t, c, "re_ref_gun")
  aimAtMonster()
  t.wait(5)
  c.mouseDown("left")
  t.wait(3)
  c.screenshot("gun_mid_shot", { settle = 1 })
  t.wait(40)
  c.mouseUp("left")
  t.wait(10)
  c.screenshot("gun_ammo_gauge_and_pickups", { settle = 1 })
  s = weaponState(t)
  t.check(s and s.ammo < 8 or (s and s.energy > 0), "gun_fired", s and s.ammo)
  t.wait(120)
  c.aimAt(nil)
  c.screenshot("gun_after_pickups", { settle = 5 })
end
