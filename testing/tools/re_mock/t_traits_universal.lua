-- Offline checks of the universal traits (SPEC "Traits for all weapons include").
-- Run from this directory after `python3 conv.py`:   lua t_traits_universal.lua
dofile("mock.lua") dofile("weapon_env.lua")
local RE = "/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/re"
local SWORD = "/items/active/reweapons/ref/re_ref_sword.activeitem"
local GUN = "/items/active/reweapons/ref/re_ref_gun.activeitem"
local STAFF = "/items/active/reweapons/ref/re_ref_staff.activeitem"

local function env(item, ...)
  local traits = {}
  for _, id in ipairs({...}) do traits[#traits + 1] = { id = id, source = "bound" } end
  local E = newWeaponEnv(item, { reTraits = traits })
  -- holder status the traits read / write
  E.health, E.maxHealth, E.absorb, E.hasAbsorb, E.added = 100, 100, 0, true, {}
  status.resourcePercentage = function(r) return E.health / E.maxHealth end
  status.resourceMax = function(r) if r == "health" then return E.maxHealth end return nil end
  status.resource = function(r) if r == "damageAbsorption" then return E.absorb end return E.health end
  status.isResource = function(r) return r == "health" or (r == "damageAbsorption" and E.hasAbsorb) end
  status.setResource = function(r, v) if r == "damageAbsorption" then E.absorb = v end end
  status.modifyResource = function(r, v) if r == "health" then E.health = math.min(E.maxHealth, E.health + v) end end
  status.modifyResourcePercentage = function(r, v) if r == "health" then E.health = math.min(E.maxHealth, E.health + v * E.maxHealth) end end
  status.addEphemeralEffect = function(n, d) E.added[#E.added + 1] = n end
  return E, E.w
end

-- taps the sword and returns the first live damage source
local function swing(E)
  E.fire = "primary" E.tick(3) E.fire = "none" E.tick(1)
  for i = 1, 40 do E.tick(1) if #E.itemSources > 0 then return E.itemSources[1] end end
end
local function settle(E) E.fire = "none" E.tick(150) end

-- ------------------------------------------------------------------ registry
do
  local E, w = env(SWORD)
  local want = {
    common = { "primary_damage", "secondary_damage", "knockback", "energy_gain", "energy_limit", "size", "attack_speed",
               "creature_damage", "npc_damage", "anti_fire", "anti_ice", "anti_electric", "anti_poison", "full_hp_damage", "low_hp_damage" },
    uncommon = { "leech_life", "max_hp_strike", "kill_heal", "kill_shield", "hit_shield", "hurt_energy", "still_energy", "calm_energy",
                 "energy_burn", "dot", "chain", "light", "mark", "vulnerability", "cheap_secondary" },
    rare = { "fear", "slow", "freeze" }
  }
  local n, bad = 0, {}
  for rarity, ids in pairs(want) do
    for _, id in ipairs(ids) do
      n = n + 1
      local def = reTraits.get(id)
      if not def or def.rarity ~= rarity or #def.categories ~= 3 or def.hidden or def.description == "" or def.name == id then bad[#bad + 1] = id end
      if def then
        for _, key in ipairs({ "icon", "script", "targetScript", "animationScript" }) do
          if def[key] and not io.open(RE .. def[key]) then bad[#bad + 1] = id .. ":" .. key end
        end
        if not def.icon then bad[#bad + 1] = id .. ":noicon" end
        for _, cat in ipairs({ "melee", "staff", "gun" }) do
          if not reTraits.canAdd(cat, {}, id) then bad[#bad + 1] = id .. ":" .. cat end
        end
      end
    end
  end
  check(n == 33 and #bad == 0, "33 traits registered: 15 common, 15 uncommon, 3 rare, icons + scripts exist", table.concat(bad, " "))
end

-- ------------------------------------------------------------------ stat traits
do
  local E, w = env(SWORD, "primary_damage", "secondary_damage", "knockback", "attack_speed")
  check(near(w:stat("primaryDamage"), 1.3) and near(w:stat("secondaryDamage"), 1.5) and near(w:stat("knockback"), 2)
    and near(w:stat("attackSpeed"), 1.4) and near(w:stat("chargeSpeed"), 1.4), "stat values")
  local ds = swing(E)
  check(ds and near(ds.damage, 11.5 * 0.5 * 1.3), "primary damage +30%", ds and ds.damage)
  check(ds and near(ds.knockback[1], 12 * 2), "melee knockback +100%", ds and ds.knockback[1])
  check(near(w.lastAttack.timeScale, 1 / 1.4), "attack speed: timeScale 1/1.4", w.lastAttack.timeScale)
  settle(E)
  -- charge time 0.8 / 1.4
  E.fire = "primary" E.tick(20)
  check(w.charge and near(w.charge.duration, 0.8 / 1.4), "charge time / 1.4", w.charge and w.charge.duration)
  E.tick(20)
  check(w.charge and w.charge.full, "full after 0.667 s (40 ticks)")
  E.fire = "none" E.tick(1)
  check(w.lastAttack.kind == "charged", "charged released")
  local cds
  for i = 1, 40 do E.tick(1) if #E.itemSources > 0 then cds = E.itemSources[1] break end end
  check(cds and near(cds.damage, 11.5 * (1.3 + 0.25) * 1.2 * 1.3), "charged damage: dps * (0.8 + 0.5 + 0.25) * 1.2 * 1.3", cds and cds.damage)
  settle(E)
  -- secondary damage +50%
  w:setEnergy(100)
  E.fire = "alt" E.tick(2)
  local sds = E.itemSources[1]
  for i = 1, 10 do if sds then break end E.tick(1) sds = E.itemSources[1] end
  check(sds and near(sds.damage, 14 * 1.5), "secondary damage +50%", sds and sds.damage)
  -- explicit {x, y} knockback follows the stat too
  local ds2 = w:buildDamageSource(w.lastAttack, {{0, 0}, {1, 0}, {1, 1}}, { damage = 1, knockback = {10, 5} })
  check(near(ds2.knockback[1], 20) and near(ds2.knockback[2], 10), "table knockback scaled")
end
do
  local E, w = env(SWORD, "energy_gain", "energy_limit", "size", "cheap_secondary")
  check(near(w.energyMax, 150), "energy limit +50%", w.energyMax)
  check(near(w:secondaryCost(), 15), "secondary cost -50%", w:secondaryCost())
  check(near(w:stat("secondaryPower"), 0.65) and near(w:stat("secondaryDamage"), 0.65), "secondary damage / effects -35%")
  local ds = swing(E)
  check(ds and near(ds.damage, 11.5 * 0.5), "no damage change", ds and ds.damage)
  E.hit(ds) E.tick(1)
  check(near(w.energy, 2.5 * 1.3), "energy gain +30%", w.energy)
  -- size: an unscaled area is scaled by 1.75, a part area is not scaled twice
  local ds2 = w:buildDamageSource(w.lastAttack, {{0, 0}, {2, 0}, {2, 2}}, { damage = 1 })
  check(near(ds2.poly[2][1], 3.5) and near(ds2.poly[3][2], 3.5), "melee area +75%")
  settle(E)
  w:setEnergy(150)
  E.fire = "alt" E.tick(2)
  local sds = E.itemSources[1]
  for i = 1, 10 do if sds then break end E.tick(1) sds = E.itemSources[1] end
  check(sds and near(sds.damage, 14 * 0.65), "cheap secondary: 35% less damage", sds and sds.damage)
  check(near(w.energy, 135), "cheap secondary: cost 15", w.energy)
end
do
  -- gun: projectile scale, knockback, muzzle offset, fire rate
  local E, w = env(GUN, "size", "knockback", "attack_speed", "light")
  local base = w.muzzleOffset
  local o = w:fireOrigin()
  check(near(o.position[1] - E.pos[1], base[1] * 1.75) and near(o.position[2] - E.pos[2], base[2] * 1.75), "muzzle follows the scaled gun")
  E.fire = "primary" E.tick(1)
  local p = E.projectiles[1]
  check(p and near(p.params.scale, 1.75), "projectile scale 1.75", p and p.params.scale)
  check(p and near(p.params.knockback, 12), "projectile knockback 6 -> 12", p and p.params.knockback)
  local acts = p and p.params.periodicActions
  check(acts and acts[#acts].action == "light" and acts[#acts].time == 0 and acts[#acts]["repeat"] == true and acts[#acts].color[1] == 150,
    "light trait: projectile carries a light action")
  check(E.anim.reDraw_light and E.anim.reDraw_light.on == true, "light trait: holder light on while attacking")
  -- auto fire: cycle 0.4 s / 1.4 = 0.2857 s -> 17.14 ticks; shots at tick 1, 19, 37 (one tick of idle between)
  E.tick(35)
  check(#E.projectiles == 2, "fire rate x1.4: 2 shots in 36 ticks (would be 2 at 0.4 s too)", #E.projectiles)
  E.tick(16)
  check(#E.projectiles == 3, "fire rate x1.4: 3 shots in 52 ticks (unscaled: 3rd at tick 51+)", #E.projectiles)
  E.fire = "none" E.tick(60)
  check(E.anim.reDraw_light.on == false, "light off when idle")
end
do
  local E, w = env(STAFF, "attack_speed")
  E.fire = "primary" E.tick(2)
  check(w.charge and near(w.charge.duration, w.charge.baseDuration / 1.4), "staff charge time / 1.4")
end

-- ------------------------------------------------------------------ target entries in sourceData
do
  local E, w = env(SWORD, "creature_damage", "npc_damage", "anti_fire", "max_hp_strike")
  local ds = swing(E)
  local t = ds.sourceData.target
  check(#t == 4 and t[1].type == "targetType" and t[1].is == "creature" and t[1].multiplier == 1.4
    and t[2].is == "npc" and t[2].multiplier == 1.4
    and t[3].type == "stat" and t[3].stat == "fireResistance" and t[3].above == 0 and t[3].multiplier == 1.5
    and t[4].type == "targetHealth" and t[4].above == 0.999 and t[4].multiplier == 2, "target entries")
  local E2, w2 = env(SWORD, "dot", "mark", "vulnerability", "slow")
  local h = swing(E2).sourceData.onHit
  check(#h == 4 and h[1].type == "dot" and h[1].fraction == 0.3 and h[1].duration == 5
    and h[2].effect == "re_trait_mark" and h[2].duration == 5
    and h[3].type == "stack" and h[3].max == 10 and h[3].duration == 5 and h[3].stats.reDamageTaken == 0.03
    and h[4].max == 3 and h[4].interval == 1 and h[4].duration == 2 and h[4].bossImmune and h[4].stats.reSlow == 0.2 and h[4].effect == "re_slow", "on-hit entries")
  local E3, w3 = env(SWORD, "fear", "freeze")
  h = swing(E3).sourceData.onHit
  check(h[1].type == "trait_fear" and h[1].script == "/re/traits/fear.target.lua" and h[1].duration == 2 and h[1].bossImmune
    and h[2].effect == "re_trait_freeze" and h[2].duration == 0.5 and h[2].cooldown == 2 and h[2].bossImmune, "fear / freeze entries")
  for _, id in ipairs({ "anti_ice", "anti_electric", "anti_poison" }) do
    local e = reTraits.get(id).target[1]
    check(e.stat == id:sub(6) .. "Resistance" and e.multiplier == 1.5 and e.above == 0, id)
  end
end

-- ------------------------------------------------------------------ attacker-conditional
do
  local E, w = env(SWORD, "full_hp_damage", "low_hp_damage")
  local ds = swing(E)
  check(near(ds.damage, 5.75 * 1.4), "full HP: +40%", ds.damage)
  settle(E) E.health = 99
  ds = swing(E)
  check(near(ds.damage, 5.75), "99% HP: no bonus", ds.damage)
  settle(E) E.health = 15
  ds = swing(E)
  check(near(ds.damage, 5.75), "exactly 15% HP: no bonus", ds.damage)
  settle(E) E.health = 14.9
  ds = swing(E)
  check(near(ds.damage, 5.75 * 1.5), "below 15% HP: +50%", ds.damage)
end

-- ------------------------------------------------------------------ sustain
do
  local E, w = env(SWORD, "leech_life", "kill_heal", "kill_shield", "hit_shield")
  E.health = 50
  local ds = swing(E)
  E.hit(ds, 40) E.tick(1)
  check(near(E.health, 50.4), "leech 1% of 40", E.health)
  check(near(E.absorb, 2) and E.added[1] == "re_trait_shield", "hit shield 2% of max HP", E.absorb)
  -- at most once per second
  E.hit(ds, 40) E.tick(1)
  check(near(E.absorb, 2), "hit shield: once per second", E.absorb)
  check(near(E.health, 50.8), "leech on every hit", E.health)
  E.tick(60)
  E.hit(ds, 10, { sourceData = { re = true, weapon = w.uid, attack = ds.sourceData.attack, noProc = true, dot = true } }) E.tick(1)
  check(near(E.absorb, 2), "hit shield ignores noProc hits", E.absorb)
  check(near(E.health, 50.9), "leech counts dot ticks", E.health)
  E.hit(ds, 10) E.tick(1)
  check(near(E.absorb, 4), "hit shield again after 1 s", E.absorb)
  -- a DOT tick arriving through the "re.remoteHit" message is a hit like any other
  local h1 = E.health
  E.handlers["re.remoteHit"](nil, nil, { targetEntityId = 2, position = {105, 50}, damageDealt = 10, healthLost = 10, hitType = "Hit", targetType = "creature",
    sourceData = { re = true, weapon = w.uid, attack = ds.sourceData.attack, noProc = true, dot = true } })
  check(near(E.health, h1 + 0.1), "remote dot tick reaches hitDealt (leech)", E.health - h1)
  E.handlers["re.remoteHit"](nil, nil, { targetEntityId = 2, damageDealt = 10, healthLost = 10, sourceData = { re = true, weapon = "other" } })
  check(near(E.health, h1 + 0.1), "remote hit of another weapon ignored")
  -- hit shield cap 20
  E.absorb = 19 E.tick(61) E.hit(ds, 10) E.tick(1)
  check(near(E.absorb, 20), "hit shield capped at 20% of max HP", E.absorb)
  E.tick(61) E.hit(ds, 10) E.tick(1)
  check(near(E.absorb, 20), "hit shield: nothing above the cap", E.absorb)
  -- kill: heal 20%, shield +10% up to 50%
  E.health = 50
  E.hit(ds, 30, { killed = true }) E.tick(1)
  check(near(E.health, 50 + 0.3 + 20), "kill heals 20% of max HP (+ leech)", E.health)
  check(near(E.absorb, 30), "kill shield +10% on top of the hit shield pool", E.absorb)
  E.hit(ds, 1, { killed = true }) E.hit(ds, 1, { killed = true }) E.hit(ds, 1, { killed = true }) E.tick(1)
  check(near(E.absorb, 50), "kill shield capped at 50% of max HP", E.absorb)
  -- a holder without the resource gets nothing and nothing breaks
  E.hasAbsorb = false E.absorb = 0
  E.hit(ds, 1, { killed = true }) E.tick(1)
  check(E.absorb == 0 and #LOG == 0, "no damageAbsorption resource: no shield, no error")
end

-- ------------------------------------------------------------------ energy
do
  local E, w = env(SWORD, "hurt_energy")
  E.tick(5)
  E.damage(5) E.tick(1)
  check(near(w.energy, 20), "+20 energy on damage taken", w.energy)
  E.damage(5) E.tick(30) E.damage(5) E.tick(1)
  check(near(w.energy, 20), "at most once per second", w.energy)
  E.tick(30) E.damage(5) E.tick(1)
  check(near(w.energy, 40), "again after 1 s", w.energy)
  E.tick(61) E.damage(5, true) E.tick(1)
  check(near(w.energy, 40), "negated damage does not count", w.energy)
end
do
  local E, w = env(SWORD, "still_energy")
  E.tick(59)
  check(near(w.energy, 0), "still: nothing before a full second", w.energy)
  E.tick(1)
  check(near(w.energy, 5), "still: +5 after 1 s", w.energy)
  E.tick(120)
  check(near(w.energy, 15), "still: +5 per second", w.energy)
  for i = 1, 30 do E.pos = { E.pos[1] + 0.05, E.pos[2] } E.tick(1) end
  E.vel = {0, -3.4}   -- resting on the ground: the reported velocity is not zero
  E.tick(59)
  check(near(w.energy, 15), "moving resets the second", w.energy)
  E.tick(1)
  check(near(w.energy, 20), "still again: +5", w.energy)
end
do
  local E, w = env(SWORD, "calm_energy")
  E.tick(60)
  check(near(w.energy, 5), "calm: +5 after 1 s idle", w.energy)
  E.tick(30)
  local ds = swing(E)
  check(w.state ~= "idle", "attacking")
  settle(E)   -- 150 ticks: the attack (cycle 0.5 + window 0.3) ends, then idle
  local e = w.energy
  check(e >= 5 and e <= 15 and near(e % 5, 0), "attacking resets the second, idle time pays again", e)
  w:setEnergy(0)
  E.fire = "primary" E.tick(120)   -- charging for 2 s
  check(near(w.energy, 0), "calm: nothing while charging", w.energy)
end
do
  local E, w = env(SWORD, "energy_burn")
  local ds = swing(E)
  check(near(ds.damage, 5.75) and w.lastAttack.data.energyBurn == nil, "burn: no energy, normal attack", ds.damage)
  settle(E)
  w:setEnergy(1.24)
  ds = swing(E)
  check(near(ds.damage, 5.75) and near(w.energy, 1.24), "burn: not enough energy (needs 1.25), nothing spent", w.energy)
  settle(E)
  w:setEnergy(10)
  ds = swing(E)
  check(near(w.energy, 10 - 1.25), "burn: paid 50% of the 2.5 budget up front", w.energy)
  check(near(ds.damage, 5.75 * 1.5) and near(w.lastAttack.data.energyBurn, 1.25), "burn: +50% damage", ds.damage)
  E.hit(ds) E.tick(1)
  check(near(w.energy, 10 - 1.25 + 2.5), "burn: the hit still grants the full budget", w.energy)
  settle(E)
  -- charged: budget 5 * 1.3 = 6.5 -> cost 3.25, damage x1.2 x1.5
  w:setEnergy(10)
  E.fire = "primary" E.tick(60) E.fire = "none" E.tick(1)
  check(w.lastAttack.kind == "charged" and near(w.energy, 10 - 3.25), "burn: charged pays 3.25 at release", w.energy)
  check(near(w.lastAttack.damageMultiplier, 1.2 * 1.5), "burn: charged x1.2 x1.5", w.lastAttack.damageMultiplier)
  settle(E)
  -- the secondary is never boosted
  w:setEnergy(100)
  E.fire = "alt" E.tick(2)
  check(w.lastAttack.kind == "secondary" and near(w.lastAttack.damageMultiplier, 1) and near(w.energy, 70), "burn: secondary untouched", w.energy)
end
do
  -- with Energy Gain +30% the cost follows what the attack would really gain
  local E, w = env(SWORD, "energy_burn", "energy_gain")
  w:setEnergy(10)
  swing(E)
  check(near(w.energy, 10 - 0.5 * 2.5 * 1.3), "burn + energy gain: cost 1.625", w.energy)
end

-- ------------------------------------------------------------------ chain
do
  local E, w = env(SWORD, "chain", "dot")
  local enemies = { 2, 11, 12, 13, 14 }
  local positions = { [2] = {105, 50}, [11] = {107, 50}, [12] = {109, 50}, [13] = {111, 50}, [14] = {130, 50} }
  world.entityQuery = function(pos, radius)
    local out = {}
    for _, id in ipairs(enemies) do
      local p = positions[id]
      if math.abs(p[1] - pos[1]) <= radius then out[#out + 1] = id end
    end
    return out
  end
  world.entityPosition = function(id) return positions[id] end
  local ds = swing(E)
  E.hit(ds, 8) E.tick(1)
  check(#E.projectiles == 3, "chain: 3 nearest other enemies in 8 blocks", #E.projectiles)
  local ok = true
  local seen = {}
  for _, p in ipairs(E.projectiles) do
    local sd = p.params.damageSourceData
    seen[sd.only] = true
    ok = ok and p.type == "re_strike" and near(p.params.power, 4) and sd.noProc == true and sd.tag == "chain" and sd.onHit == nil
      and sd.kind == "trait" and sd.only ~= 2 and near(p.pos[1], positions[sd.only][1])
  end
  check(ok and seen[11] and seen[12] and seen[13] and not seen[14], "chain: 50% damage, noProc, no on-hit entries, targeted, never the original target")
  local d = E.anim.reDraw_chain
  check(d and d.seq == 1 and #d.links == 3 and near(d.links[1][1], 105) and near(d.links[1][3], 107), "chain: arcs published")
  -- a chain hit coming back does not chain again
  local n = #E.projectiles
  E.hit({ sourceData = E.projectiles[1].params.damageSourceData }, 4, { targetEntityId = 11 }) E.tick(1)
  check(#E.projectiles == n, "chain hits do not chain")
  check(w.lastAttack.kind == "trait" and w.energy == 2.5, "chain hits grant no energy", w.energy)
  -- no other enemy around: nothing
  enemies = { 2 }
  E.hit(ds, 8) E.tick(1)
  check(#E.projectiles == n and E.anim.reDraw_chain.seq == 1, "chain: no targets, no arcs")
end

-- ------------------------------------------------------------------ target side: fear handler, only
do
  local S = { stats = {}, health = 100, maxHealth = 100, effects = {} }
  entity = { id = function() return 7 end }
  world = { entityType = function() return S.type or "monster" end, monsterType = function() return "poptop" end, distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end }
  mcontroller = { position = function() return {10, 0} end }
  status = {
    stat = function(n) return S.stats[n] or 0 end,
    isResource = function(n) return n == "health" end,
    resource = function() return S.health end, resourceMax = function() return S.maxHealth end,
    resourcePositive = function() return S.health > 0 end,
    statusProperty = function(n, d) return d end,
    addEphemeralEffect = function(n, d, src) S.effects[#S.effects + 1] = { n, d, src } end,
    setPersistentEffects = function() end, clearPersistentEffects = function() end,
  }
  init, update = nil, nil
  function applyDamageRequest(dr)
    local lost = math.min(S.health, dr.damage)
    S.health = S.health - lost
    return {{ sourceEntityId = dr.sourceEntityId, targetEntityId = 7, position = {10, 0}, damageDealt = dr.damage, healthLost = lost, hitType = "hit" }}
  end
  resetRequire() re, reTarget, reTraits = nil, nil, nil
  require "/scripts/re/damagepipeline.lua"
  local fear = { type = "trait_fear", script = "/re/traits/fear.target.lua", effect = "re_trait_fear", duration = 2, bossImmune = true, targetTypes = { "creature", "npc" } }
  local function req(weapon, extra)
    local sd = { re = true, weapon = weapon, attack = 1, kind = "basic", slot = "primary", element = "physical", onHit = { fear } }
    for k, v in pairs(extra or {}) do sd[k] = v end
    return { damage = 1, damageType = "Damage", sourceEntityId = 3, sourceData = sd }
  end
  -- a chain hit first: it carries no entries and must not use up the fear
  applyDamageRequest({ damage = 1, damageType = "Damage", sourceEntityId = 3, sourceData = { re = true, weapon = "A", noProc = true, only = 7 } })
  check(#S.effects == 0, "chain hit applies nothing")
  applyDamageRequest(req("A"))
  check(#S.effects == 1 and S.effects[1][1] == "re_trait_fear" and S.effects[1][2] == 2 and S.effects[1][3] == 3, "fear on the first direct hit, attributed to the attacker")
  applyDamageRequest(req("A")) applyDamageRequest(req("A"))
  check(#S.effects == 1, "fear only once per weapon and enemy")
  applyDamageRequest(req("B"))
  check(#S.effects == 2, "another weapon fears once more")
  -- DOT ticks are handed to the attacker's weapon by entity message
  local sent = {}
  world.sendEntityMessage = function(id, msg, n) sent[#sent + 1] = { id, msg, n } end
  applyDamageRequest({ damage = 1, damageType = "IgnoresDef", sourceEntityId = 3, sourceData = { re = true, weapon = "A", attack = 1, noProc = true, dot = true } })
  check(#sent == 1 and sent[1][1] == 3 and sent[1][2] == "re.remoteHit" and sent[1][3].sourceData.dot == true and sent[1][3].killed == false, "dot tick forwarded to the attacker")
  applyDamageRequest(req("A"))
  check(#sent == 1, "direct hits are not forwarded")
  -- sourceData.only
  local n = applyDamageRequest(req("C", { only = 8 }))
  check(#n == 0 and #S.effects == 2, "only = other entity: request skipped")
  n = applyDamageRequest(req("C", { only = 7 }))
  check(#n == 1 and #S.effects == 3, "only = this entity: applied")
  -- boss: immune, and the first hit is used up
  S.stats.reBoss = 1
  applyDamageRequest(req("D"))
  S.stats.reBoss = 0
  applyDamageRequest(req("D"))
  check(#S.effects == 3, "bosses are immune to fear")
  check(#LOG == 0, "no warnings", LOG[1])
end

print("FAILS", FAILS or 0, "LOG", #LOG)
