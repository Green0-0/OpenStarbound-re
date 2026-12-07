-- Shared helpers of the trait scenarios (sim/combat/traits/*.lua):
--   require "/sbtest/fixtures/combat/re_traits.lua"   -> global table RT
-- Everything goes through the real weapon: a reference re-weapon whose item parameters
-- carry "reTraits". Targets are poptops whose status controller also runs
-- /sbtest/fixtures/combat/statusprobe.lua, so the scenario can read every damage request
-- they received AFTER the re damage pipeline modified it (request.damage is the final
-- pre-armour damage, request.sourceData the full sourceData of the hit).

RT = {}

RT.SWORD_BASIC = 11.5 * 0.5      -- re_ref_sword combo step 1: baseDps * cycleTime
RT.SWORD_ENERGY = 5 * 0.5        -- energyGainRate * cycleTime
RT.GUN_SHOT = 9 * 0.4            -- re_ref_gun: baseDps * cycleTime
RT.HALF_WIDTH = 1.3125           -- poptop collision poly half width

local PROBE = { "/stats/monster_primary.lua", "/sbtest/fixtures/combat/statusprobe.lua" }

-- The held re-weapon's own view of itself ("re.weaponState" / "re.refill" entity messages).
function RT.weaponState(t, message, ...)
  local promise = world.sendEntityMessage(t.world.playerId(), message or "re.weaponState", ...)
  for _ = 1, 5 do
    if promise:finished() then break end
    t.wait(1)
  end
  t.require(promise:finished() and promise:succeeded(), "weapon_answers_" .. (message or "re.weaponState"), promise:error())
  return promise:result()
end

-- Same without waiting or failing: nil when the answer is not there immediately.
function RT.peek(t)
  local promise = world.sendEntityMessage(t.world.playerId(), "re.weaponState")
  if promise:finished() and promise:succeeded() then return promise:result() end
  return nil
end

-- Sets the weapon's energy (ammo is refilled to its maximum).
function RT.setEnergy(t, energy)
  return RT.weaponState(t, "re.refill", energy)
end

function RT.item(name, traits)
  local list = jarray()
  for _, id in ipairs(traits or {}) do list[#list + 1] = { id = id, source = "bound" } end
  return { name = name, count = 1, parameters = { reTraits = list } }
end

-- Puts the player on the home spot (10 blocks left of the spawn point). Returns the position.
function RT.home(t)
  local sp = t.world.spawnPoint()
  t.world.playerSetPosition({ sp[1] - 10, sp[2] })
  t.wait(6)
  return t.world.playerInfo().position
end

-- Equips `name` with exactly `traits` (list of ids). Returns the weapon state.
function RT.equip(t, name, traits, label)
  label = label or (name .. "_" .. table.concat(traits or {}, "+"))
  t.require(t.world.playerEquip("primary", RT.item(name, traits)), label .. "_equipped")
  t.wait(20)
  t.eq(t.world.playerInfo().primaryItem, name, label .. "_in_hand")
  local s = RT.weaponState(t)
  local have = {}
  for _, id in ipairs(s.traits or {}) do have[#have + 1] = id end
  t.eq(table.concat(have, ","), table.concat(traits or {}, ","), label .. "_has_its_traits")
  return s
end

-- Spawns a probed poptop `dx` blocks right of `origin`.
-- opts: health (maxHealth stat base value; the level-1 monster has 0.45x that; default 4000),
--       stats ({ name = baseValue }), grit (default 1: no knockback, no knockback stun),
--       pinned (default true: paralysed for the whole scenario), dy, type, aggressive
function RT.target(t, origin, dx, opts)
  opts = opts or {}
  local stats = { maxHealth = { baseValue = opts.health or 4000 }, grit = { baseValue = opts.grit or 1 } }
  for name, value in pairs(opts.stats or {}) do stats[name] = { baseValue = value } end
  local id = t.world.spawnMonster(opts.type or "poptop", { origin[1] + dx, origin[2] + (opts.dy or 1) }, {
    level = 1, aggressive = opts.aggressive == true,
    statusSettings = { primaryScriptSources = PROBE, stats = stats }
  })
  t.require(id ~= nil, (opts.label or "target") .. "_spawned")
  -- entity ids are reused: drop what a removed entity with this id recorded
  world.setProperty("sbtest.probe.requests." .. id, nil)
  world.setProperty("sbtest.probe.inflicted." .. id, nil)
  t.wait(opts.settle or 30)
  if opts.pinned ~= false then
    t.world.applyStatusEffect(id, "paralysis", 3600)
    t.wait(3)
  end
  -- a swing still active from the previous step can hit the new target while it settles:
  -- start its record clean
  world.setProperty("sbtest.probe.requests." .. id, nil)
  world.setProperty("sbtest.probe.inflicted." .. id, nil)
  return id
end

-- Every damage request `id` received so far (after the pipeline), oldest first.
function RT.requests(id)
  return world.getProperty("sbtest.probe.requests." .. id) or {}
end

-- Requests that are direct hits of a re-weapon (no chain / dot / strike hits).
function RT.direct(id)
  local out = {}
  for _, r in ipairs(RT.requests(id)) do
    local sd = r.sourceData
    if type(sd) == "table" and sd.re and not sd.noProc then out[#out + 1] = r end
  end
  return out
end

-- Requests whose sourceData has `key` set (e.g. "dot") or tag == key.
function RT.tagged(id, key)
  local out = {}
  for _, r in ipairs(RT.requests(id)) do
    local sd = r.sourceData
    if type(sd) == "table" and (sd[key] == true or sd.tag == key) then out[#out + 1] = r end
  end
  return out
end

function RT.last(list) return list[#list] end

-- A tap of the primary button aimed at `aim` (basic attack of the sword, one shot of the gun).
function RT.tap(t, aim, after)
  t.world.playerFire("primary", 3, aim)
  t.wait(after or 60)
end

-- Taps at `target` and returns its newest direct request (nil when the swing missed).
function RT.hit(t, target, after)
  local before = #RT.direct(target)
  RT.tap(t, t.world.position(target), after)
  local list = RT.direct(target)
  if #list > before then return list[#list] end
  return nil
end

function RT.hasEffect(t, id, effect)
  for _, name in ipairs(t.world.statusEffects(id) or {}) do
    if name == effect then return true end
  end
  return false
end

function RT.remove(t, ...)
  for _, id in ipairs({ ... }) do
    if t.world.exists(id) then t.world.remove(id) end
  end
  t.wait(2)
end
