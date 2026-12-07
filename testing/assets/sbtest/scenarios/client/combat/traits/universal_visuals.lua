--! tier: client
--! tags: combat, reweapon, traits, visual
--! description: Screenshots of the universal trait visuals: chain arcs, mark outline + light, freeze tint, fear flee, shield outline, attack light
--! timeout: 3600

scenario = {
  world = { type = "arena" }
}

local function item(name, traits)
  local list = jarray()
  for _, id in ipairs(traits) do list[#list + 1] = { id = id, source = "bound" } end
  return { name = name, count = 1, parameters = { reTraits = list } }
end

local function weaponState(t)
  local promise = world.sendEntityMessage(player.id(), "re.weaponState")
  for _ = 1, 10 do
    if promise:finished() then break end
    t.wait(1)
  end
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

local function equip(t, c, name, traits)
  c.equip(item(name, traits))
  t.wait(30)
  local s = weaponState(t)
  t.check(s ~= nil and #s.traits == #traits, name .. "_with_" .. table.concat(traits, "+"), s and table.concat(s.traits, ","))
  return s
end

-- A poptop that survives everything and stays put (grit 1 = no knockback; paralysed).
local function spawn(t, pos, health, pinned)
  local id = t.world.spawnMonster("poptop", pos, {
    level = 1, aggressive = false,
    statusSettings = { stats = { maxHealth = { baseValue = health or 4000 }, grit = { baseValue = 1 } } }
  })
  t.require(type(id) == "number" and id ~= 0, "monster_spawned", id)
  t.require(t.waitUntil(function() return world.entityExists(id) end, 120, "monster_visible_on_client"), "monster_replicated")
  if pinned ~= false then t.world.applyStatusEffect(id, "paralysis", 600) end
  return id
end

local function has(t, id, effect)
  for _, name in ipairs(t.world.statusEffects(id) or {}) do
    if name == effect then return true end
  end
  return false
end

function scenario.run(t)
  local c = t.client
  t.require(c.waitGrounded(300), "grounded")
  local p = c.position()
  c.closeWindows()

  -- ------------------------------------------------------------ chain + mark + freeze (gun)
  local a = spawn(t, { p[1] + 5, p[2] })
  local b = spawn(t, { p[1] + 9, p[2] })
  local d = spawn(t, { p[1] + 12, p[2] })
  t.wait(40)
  equip(t, c, "re_ref_gun", { "chain", "mark", "freeze", "kill_shield" })
  local aim = world.entityPosition(a) or { p[1] + 5, p[2] }
  c.aimAt(aim)
  t.wait(5)
  c.screenshot("before_shot", { settle = 2 })
  -- the arcs live for 0.22 s: capture right after the hit, twice
  c.mouseDown("left") t.wait(2) c.mouseUp("left")
  t.wait(4)
  c.screenshot("chain_arcs_1", { settle = 1 })
  c.screenshot("chain_arcs_2", { settle = 2 })
  t.check(has(t, a, "re_trait_mark"), "shot_target_marked")
  c.screenshot("mark_glow_freeze_tint", { settle = 1 })
  t.wait(40)
  c.screenshot("mark_glow_after_freeze", { settle = 1 })

  -- ------------------------------------------------------------ shield (kill a weak target)
  local weak = spawn(t, { p[1] + 3, p[2] }, 2, false)
  t.wait(20)
  c.aimAt(world.entityPosition(weak) or { p[1] + 3, p[2] })
  t.wait(5)
  c.mouseDown("left") t.wait(2) c.mouseUp("left")
  t.wait(25)
  local pool = status.resource("damageAbsorption")
  local _, maxHealth = c.health()
  t.check(math.abs(pool - 0.1 * maxHealth) < 0.01, "kill_shield_10_percent_on_client", pool)
  c.screenshot("shield_outline", { settle = 2 })
  t.wait(60)

  -- ------------------------------------------------------------ fear (sword)
  equip(t, c, "re_ref_sword", { "fear", "light", "hit_shield" })
  local runner = spawn(t, { p[1] + 3, p[2] }, 4000, false)
  t.wait(30)
  local rp = world.entityPosition(runner) or { p[1] + 3, p[2] }
  c.aimAt(rp)
  t.wait(3)
  c.mouseDown("left") t.wait(3) c.mouseUp("left")
  t.wait(6)
  -- mid swing: the light trait lights the holder
  c.screenshot("sword_swing_attack_light", { settle = 1 })
  t.wait(35)
  c.screenshot("fear_running_away", { settle = 1 })
  t.check(has(t, runner, "re_trait_fear"), "runner_feared")
  local rp2 = world.entityPosition(runner)
  t.check(rp2 ~= nil and rp2[1] - rp[1] > 1.5, "runner_moved_away", rp2 and (rp2[1] - rp[1]))
  t.wait(120)
  c.aimAt(nil)
  c.screenshot("after", { settle = 5 })
end
