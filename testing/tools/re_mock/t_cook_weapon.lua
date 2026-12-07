-- Offline checks of the cooking overhaul's weapon side (system trait cook_food,
-- /scripts/cook/foodweapon.lua). Run from this directory after `python3 conv.py`:
--   lua t_cook_weapon.lua        (target side: lua t_cook_target.lua)
dofile("mock.lua") dofile("weapon_env.lua")
local SWORD = "/items/active/reweapons/ref/re_ref_sword.activeitem"
local GUN = "/items/active/reweapons/ref/re_ref_gun.activeitem"

-- the cook mod's /re/combat.config.patch, applied by hand
ASSETS["/re/combat.config"].systemTraits = { "cook_food" }

local FOOD = { stats = {}, totals = {}, props = {} }
local CLOCK = 1000

local function env(item, totals, stats, traits)
  FOOD.totals, FOOD.stats, FOOD.props = totals or {}, stats or {}, {}
  local list = {}
  for _, id in ipairs(traits or {}) do list[#list + 1] = { id = id, source = "bound" } end
  local E = newWeaponEnv(item, { reTraits = list, reEnergy = 0 })
  E.health, E.maxHealth, E.absorb, E.added, E.props = 100, 100, 0, {}, FOOD.props
  status.stat = function(n) return FOOD.stats[n] or 0 end
  status.statusProperty = function(n, d)
    if n == "cookTotals" then return FOOD.totals end
    local v = FOOD.props[n] if v == nil then return d end return v
  end
  status.setStatusProperty = function(n, v) FOOD.props[n] = v end
  status.resourcePercentage = function(r) return E.health / E.maxHealth end
  status.resourceMax = function(r) if r == "health" then return E.maxHealth end return nil end
  status.resource = function(r) if r == "damageAbsorption" then return E.absorb end return E.health end
  status.isResource = function(r) return r == "health" or r == "damageAbsorption" end
  status.setResource = function(r, v) if r == "damageAbsorption" then E.absorb = v end end
  status.modifyResource = function(r, v) if r == "health" then E.health = math.min(E.maxHealth, E.health + v) end end
  status.modifyResourcePercentage = function(r, v) if r == "health" then E.health = math.min(E.maxHealth, E.health + v * E.maxHealth) end end
  status.addEphemeralEffect = function(n, d) E.added[#E.added + 1] = { n, d } end
  world.time = function() return CLOCK end
  world.cookWorld = function() return { id = "CelestialWorld:1:2:3:4" } end
  world.entityPosition = function(id) return { 105 + (id or 0) % 7, 50 } end
  E.enemies = {}
  world.entityQuery = function() return E.enemies end
  -- let the trait poll the food (pollInterval 0.25 s) and refresh the stats
  E.tick(20)
  return E, E.w
end

local function trait(w) return w.systemTraits[1] end

local function swing(E)
  E.itemSources = {}
  E.fire = "primary" E.tick(3) E.fire = "none" E.tick(1)
  for i = 1, 40 do E.tick(1) if #E.itemSources > 0 then return E.itemSources[1] end end
end
local function settle(E) E.fire = "none" E.tick(150) end

local function entry(sd, list, typ)
  for _, e in ipairs(sd[list] or {}) do if e.type == typ then return e end end
end

local BASE = 11.5 * 0.5   -- re_ref_sword combo step 1

-- ------------------------------------------------------------------ attachment
do
  local E, w = env(SWORD)
  check(w.systemTraits and #w.systemTraits == 1 and w.systemTraits[1].id == "cook_food", "cook_food attached as a system trait")
  check(not w:hasTrait("cook_food") and #w:describe().traits == 0, "not listed: hasTrait false, re.weaponState traits empty")
  local def = reTraits.get("cook_food")
  check(def and def.hidden and not reTraits.canAdd("melee", {}, "cook_food") and #reTraits.candidates("gun", {}) > 0
    and not re.contains(reTraits.candidates("melee", {}), "cook_food"), "hidden, never rolled, cannot be put on an item")
  local cleaned = reTraits.validate("melee", { { id = "cook_food" } })
  check(#cleaned == 0, "validate drops it from item lists")
  local ds = swing(E)
  check(ds and near(ds.damage, BASE) and entry(ds.sourceData, "target", "cook_target") == nil and entry(ds.sourceData, "onHit", "cook_proc") == nil,
    "no food: damage and sourceData unchanged", ds and ds.damage)
  -- still works next to 4 real traits
  local E2, w2 = env(SWORD, nil, nil, { "primary_damage", "knockback", "leech_life", "chain" })
  check(#w2.traits.instances == 4 and #w2.systemTraits == 1, "4 item traits + the system trait")
end

-- ------------------------------------------------------------------ bridge
do
  local stats = { reFood_attackSpeed = 0.2, reFood_chargeSpeed = 0.3, reFood_pierce = 1, reFood_bounces = 2, reFood_energyMax = 0.5,
                  reFood_damage = 0.5, reFood_primaryDamage = 0.1, reFood_secondaryCost = -0.25, reFood_knockback = 1.0,
                  reFood_size = 0.2, reFood_projectileSpeed = 0.5, reFood_ammoMax = 0.5 }
  local E, w = env(SWORD, {}, stats, { "attack_speed" })
  check(near(w:stat("attackSpeed"), 1.6) and near(w:stat("chargeSpeed"), 1.7), "attackSpeed: trait 0.4 + food 0.2; chargeSpeed 0.4 + 0.3", w:stat("attackSpeed"))
  check(w:stat("pierce") == 1 and w:stat("bounces") == 2, "add stats: pierce, bounces")
  check(near(w.energyMax, 150), "energyMax +50% -> 150", w.energyMax)
  check(near(w:stat("damage"), 1), "reFood_damage skipped (powerMultiplier already carries core_damage)")
  check(near(w:secondaryCost(), 30 * 0.75), "secondaryCost -25%", w:secondaryCost())
  local ds = swing(E)
  check(ds and near(ds.damage, BASE * 1.1), "primaryDamage +10%", ds and ds.damage)
  check(ds and near(ds.knockback[1], 12 * 2), "knockback +100%", ds and ds.knockback[1])
  -- food changes at run time: re-aggregated within one poll
  FOOD.stats.reFood_attackSpeed = 0.5
  E.tick(16)
  check(near(w:stat("attackSpeed"), 1.9), "stats refresh when the food changes", w:stat("attackSpeed"))
  FOOD.stats = {}
  E.tick(16)
  check(near(w:stat("attackSpeed"), 1.4) and near(w.energyMax, 100) and w:stat("pierce") == 0, "and drop back when it ends")
  -- energy above the base max survives drawing the weapon
  FOOD.stats = { reFood_energyMax = 0.5 }
  local E3 = newWeaponEnv(SWORD, { reTraits = {}, reEnergy = 140 })
  status.stat = function(n) return FOOD.stats[n] or 0 end
  status.statusProperty = function(n, d) if n == "cookTotals" then return {} end return d end
  -- (the env's status mock was built before init: re-run init with food stats in place)
  E3.w.systemTraits[1].state.restoreEnergy = 140
  E3.w.systemTraits[1].state.bridge = cookWeapon.bridge(E3.w.systemTraits[1], E3.w)
  E3.w:refreshStats()
  E3.tick(1)
  check(near(E3.w.energyMax, 150) and near(E3.w.energy, 140), "stored energy 140 restored under a food energyMax of 150", E3.w.energy)
  -- gun: projectile stats
  local G, g = env(GUN, {}, { reFood_projectileSpeed = 0.5, reFood_pierce = 1, reFood_ammoMax = 0.5 })
  check(g.ammoMax == math.floor(g.cfg.ammoMax * 1.5 + 0.5), "ammoMax +50%", g.ammoMax)
  G.fire = "primary" G.tick(1) G.fire = "none" G.tick(1)
  local p = G.projectiles[#G.projectiles]
  check(p and p.params.pierceCount and p.params.pierceCount >= 1, "projectile pierce +1", p and p.params.pierceCount)
end

-- ------------------------------------------------------------------ crit + element
do
  local E, w = env(SWORD, { off_critchance = 100, off_critdmg = 50 })
  local ds = swing(E)
  check(ds and near(ds.damage, BASE * 2.0), "crit: x(1.5 + 0.5)", ds and ds.damage)
  check(w.lastAttack.data.cookCrit == true, "crit stored on the attack")
  local t, p = entry(ds.sourceData, "target", "cook_target"), entry(ds.sourceData, "onHit", "cook_proc")
  check(t and t.crit and p and p.crit and t.script == "/scripts/cook/foodweapon.target.lua", "crit marks the hit (stronghit on the target)")
  settle(E)
  FOOD.totals = { off_critchance = 0, off_critdmg = 50 }
  E.tick(16)
  ds = swing(E)
  check(ds and near(ds.damage, BASE) and not w.lastAttack.data.cookCrit, "0% chance: no crit", ds and ds.damage)
  -- statistical: 25% chance
  settle(E)
  FOOD.totals = { off_critchance = 25 }
  E.tick(16)
  local tr, crits = trait(w), 0
  math.randomseed(7)
  for i = 1, 4000 do if cookWeapon.crit(tr, { kind = "basic", data = {} }) then crits = crits + 1 end end
  check(crits > 850 and crits < 1150, "25% crit chance", crits)
  FOOD.totals = { off_critchance = 100 }
  E.tick(16)
  check(cookWeapon.crit(tr, { kind = "trait", data = {} }) == false, "trait attacks never crit")
end
do
  local E, w = env(SWORD, { off_el_physical = 20, off_el_fire = 50 })
  local ds = swing(E)
  check(ds and near(ds.damage, BASE * 1.2), "off_el_physical +20% (sword is physical), fire ignored", ds and ds.damage)
  local fireAtk = w:newFreeAttack({ element = "fire" })
  fireAtk.kind = "basic"
  check(near(w:attackDamage(fireAtk, { base = 10 }), 15 * w:stat("primaryDamage")), "fire attack +50%")
end

-- ------------------------------------------------------------------ holder situational
do
  local E, w = env(SWORD, { sit_fullhp_self = 30, sit_lowhp_self = 50 })
  local tr = trait(w)
  local a = { kind = "basic", element = "physical", data = {} }
  check(near(cookWeapon.holderBonus(tr, w, a), 0.3), "full HP +30%")
  E.health = 20
  check(near(cookWeapon.holderBonus(tr, w, a), 0.5), "below 30% HP +50%")
  E.health = 50
  check(near(cookWeapon.holderBonus(tr, w, a), 0), "in between: nothing")
end
do
  local E, w = env(SWORD, { sit_airborne = 40, sit_grounded = 10, sit_still = 20, sit_moving = 30 })
  local tr = trait(w)
  local a = { kind = "basic", element = "physical", data = {} }
  E.vel = {0, 0} E.tick(40)
  check(near(cookWeapon.holderBonus(tr, w, a), 0.1 + 0.2), "grounded + still (after 0.5 s)", cookWeapon.holderBonus(tr, w, a))
  E.vel = {8, 0} E.tick(1)
  check(near(cookWeapon.holderBonus(tr, w, a), 0.1 + 0.3), "grounded + running")
  E.onGround = false E.tick(1)
  check(near(cookWeapon.holderBonus(tr, w, a), 0.4), "airborne")
  E.onGround = true E.vel = {0, 0}
end
do
  local E, w = env(SWORD, { sit_crowd = 10, sit_alone = 25 })
  local tr = trait(w)
  local a = { kind = "basic", element = "physical", data = {} }
  E.enemies = { 11, 12, 13 }
  E.tick(20)
  check(near(cookWeapon.holderBonus(tr, w, a), 0.3), "crowd: 3 enemies x 10%")
  E.enemies = { 11, 12, 13, 14, 15, 16, 17 } E.tick(20)
  check(near(cookWeapon.holderBonus(tr, w, a), 0.5), "crowd capped at 5")
  E.enemies = { 11 } E.tick(20)
  check(near(cookWeapon.holderBonus(tr, w, a), 0.1 + 0.25), "alone (only the target near)")
end
do
  local E, w = env(SWORD, { sit_momentum = 10, sit_fullenergy = 20, sit_shielded = 15 })
  local tr = trait(w)
  local a = { kind = "basic", element = "physical", data = {} }
  check(near(cookWeapon.holderBonus(tr, w, a), 0), "no kills, empty gauge, no shield")
  local ds = swing(E)
  for i = 1, 7 do E.hit(ds, 5, { killed = true, targetEntityId = 20 + i }) E.tick(1) end
  check(near(cookWeapon.holderBonus(tr, w, a), 0.5), "momentum: 7 kills -> 5 stacks x 10%", cookWeapon.holderBonus(tr, w, a))
  CLOCK = CLOCK + 11
  check(near(cookWeapon.holderBonus(tr, w, a), 0), "momentum expires after 10 s")
  -- momentum is only valid on the world (and clock) that recorded it
  for i = 1, 3 do E.hit(ds, 5, { killed = true, targetEntityId = 70 + i }) E.tick(1) end
  check(near(cookWeapon.holderBonus(tr, w, a), 0.3), "momentum: 3 fresh kills")
  local saved = CLOCK
  CLOCK = 50   -- warped to a world whose clock is behind: now - t < 0
  check(near(cookWeapon.holderBonus(tr, w, a), 0) and FOOD.props.cookKills == nil, "future kill times (smaller clock) are dropped, property cleared")
  CLOCK = saved
  for i = 1, 3 do E.hit(ds, 5, { killed = true, targetEntityId = 80 + i }) E.tick(1) end
  FOOD.props.cookKills.world = "CelestialWorld:other"
  check(near(cookWeapon.holderBonus(tr, w, a), 0) and FOOD.props.cookKills == nil, "kills recorded on another world are dropped")
  FOOD.props.cookKills = { world = cookWeapon.worldKey(), times = { CLOCK - 1, CLOCK - 30, CLOCK + 5, "x" } }
  check(near(cookWeapon.holderBonus(tr, w, a), 0.1) and #FOOD.props.cookKills.times == 1, "only 0 <= now - t <= 10 counts, the rest is pruned")
  FOOD.props.cookKills = nil
  w:setEnergy(90) E.absorb = 5
  check(near(cookWeapon.holderBonus(tr, w, a), 0.35), "energy > 80% + barrier up")
  settle(E)
  -- the bonuses reach computeDamage
  local ds2 = swing(E)
  check(ds2 and near(ds2.damage, BASE * 1.35), "holder bonus in the damage", ds2 and ds2.damage)
end

-- ------------------------------------------------------------------ sourceData entries
do
  local totals = { sit_creatures = 20, sit_npcs = 30, sit_bosses = 40, sit_fresh_target = 50, sit_execute = 60, sit_close = 10,
                   sit_far = 15, sit_firsthit = 25, sit_ramp = 5, sit_debuffed = 35, off_anti_fire = 45, off_anti_ice = 5,
                   proc_burn = 10, proc_chill = 20, proc_freeze = 5, proc_fear = 30, proc_poison = 100, proc_bleed = 25,
                   proc_mark = 40, proc_stun = 15, proc_radiate = 25, proc_corrode = 25, proc_entangle = 15, proc_blind = 20, proc_sticky = 30 }
  local E, w = env(SWORD, totals)
  local ds = swing(E)
  local t, p = entry(ds.sourceData, "target", "cook_target"), entry(ds.sourceData, "onHit", "cook_proc")
  check(t and near(t.c, 0.2) and near(t.n, 0.3) and near(t.b, 0.4) and near(t.fr, 0.5) and near(t.ex, 0.6) and near(t.cl, 0.1)
    and near(t.fa, 0.15) and near(t.fh, 0.25) and near(t.rp, 0.05) and near(t.db, 0.35) and near(t.an.fire, 0.45) and near(t.an.ice, 0.05)
    and not t.crit, "cook_target carries every target-side sit_* and off_anti_*")
  check(p and near(p.p.burn, 0.1) and near(p.p.chill, 0.2) and near(p.p.freeze, 0.05) and near(p.p.fear, 0.3) and near(p.p.poison, 1)
    and near(p.p.bleed, 0.25) and near(p.p.mark, 0.4) and near(p.p.stun, 0.15) and near(p.p.radiate, 0.25) and near(p.p.corrode, 0.25)
    and near(p.p.entangle, 0.15) and near(p.p.blind, 0.2) and near(p.p.sticky, 0.3), "cook_proc carries every target-side proc chance")
  -- noProc hits carry nothing
  local sd = w:sourceData(w.lastAttack, { noProc = true, tag = "x" })
  check(entry(sd, "target", "cook_target") == nil and entry(sd, "onHit", "cook_proc") == nil, "noProc hits: no food entries")
  -- gun projectiles get them too
  local G, g = env(GUN, totals)
  G.fire = "primary" G.tick(1) G.fire = "none" G.tick(1)
  local pr = G.projectiles[#G.projectiles]
  local psd = pr and pr.params.damageSourceData
  check(psd and entry(psd, "target", "cook_target") and entry(psd, "onHit", "cook_proc"), "projectile sourceData carries the entries")
end

-- ------------------------------------------------------------------ hits and kills
do
  local E, w = env(SWORD, { proc_lifeleech = 3, sus_onhit = 1, shd_onhit = 2, proc_energyleech = 100 })
  E.health = 50
  local ds = swing(E)
  E.hit(ds, 10) E.tick(1)
  check(near(E.health, 50 + 0.3 + 1), "leech 3% of 10 + heal on hit 1% max HP", E.health)
  check(near(E.absorb, 2), "shield on hit 2% max HP", E.absorb)
  check(near(w.energy, 2.5 + 3), "siphon +3 energy (+2.5 normal gain)", w.energy)
  E.hit(ds, 10, { targetEntityId = 3 }) E.tick(1)
  check(near(E.health, 50 + 0.6 + 1) and near(E.absorb, 2), "heal on hit 0.5 s / shield 1 s cooldowns", E.health)
  E.tick(31)
  E.hit(ds, 10, { targetEntityId = 4 }) E.tick(1)
  check(near(E.health, 50 + 0.9 + 2), "heal on hit again after 0.5 s", E.health)
  E.tick(30)
  for i = 1, 15 do E.hit(ds, 10, { targetEntityId = 30 + i }) E.tick(61) end
  check(near(E.absorb, 20), "shield on hit capped at 20% max HP", E.absorb)
  -- noProc hits: leech only
  local h = E.health
  E.hit(ds, 10, { sourceData = { re = true, weapon = w.uid, attack = w.lastAttack.id, noProc = true, dot = true } }) E.tick(1)
  check(near(E.health - h, 0.3), "DOT ticks leech, nothing else", E.health - h)
end
do
  local E, w = env(SWORD, { sus_onkill = 5, shd_onkill = 10, en_onkill = 20, mob_postkill = 30 })
  E.health = 50
  local ds = swing(E)
  E.hit(ds, 10, { killed = true }) E.tick(1)
  check(near(E.health, 55) and near(E.absorb, 10), "kill: +5% HP, +10% shield", E.health)
  check(near(w.energy, 2.5 + 20), "kill: +20 energy", w.energy)
  local pk
  for _, e in ipairs(E.added) do if e[1] == "cook_postkill" then pk = e end end
  check(pk and pk[2] == 3 and near(FOOD.props.cookPostKillSpeed, 0.3), "kill: cook_postkill 3 s at +30% speed")
  for i = 1, 6 do E.hit(ds, 10, { killed = true, targetEntityId = 40 + i }) E.tick(1) end
  check(near(E.absorb, 50), "shield on kill capped at 50%", E.absorb)
  -- kills of "other" targets (objects) do nothing
  local h = E.health
  E.hit(ds, 10, { killed = true, targetType = "other", targetEntityId = 60 }) E.tick(1)
  check(E.health == h, "objects are not kills")
end
do
  -- weapon-side procs: shock (other enemy, 40%), chain (other enemy, 50%), starfall (same target, 60%)
  local E, w = env(SWORD, { proc_shock = 100, proc_chain = 100, proc_cosmic = 100 })
  E.enemies = { 2, 9 }
  local ds = swing(E)
  local n0 = #E.projectiles
  local lastBefore, countBefore = w.lastAttack, w.attackCount
  E.hit(ds, 10, { targetEntityId = 2 }) E.tick(1)
  local got = {}
  for i = n0 + 1, #E.projectiles do
    local p = E.projectiles[i]
    local sd = p.params.damageSourceData
    got[sd.tag] = { type = p.type, power = p.params.power, only = sd.only, noProc = sd.noProc, element = sd.element }
  end
  check(got.cook_shock and got.cook_shock.only == 9 and near(got.cook_shock.power, 4) and got.cook_shock.type == "re_lightningstrike"
    and got.cook_shock.noProc and got.cook_shock.element == "electric", "shock: 40% to the other enemy, noProc", got.cook_shock and got.cook_shock.power)
  check(got.cook_chain and got.cook_chain.only == 9 and near(got.cook_chain.power, 5), "chain: 50% to the other enemy")
  check(got.cook_cosmic and got.cook_cosmic.only == 2 and near(got.cook_cosmic.power, 6) and got.cook_cosmic.element == "cosmic", "starfall: 60% cosmic on the target")
  check(w.lastAttack == lastBefore and w.attackCount == countBefore, "proc attacks do not replace lastAttack / attackCount")
  -- proc hits do not proc again
  local n1 = #E.projectiles
  E.hit({ sourceData = E.projectiles[n0 + 1].params.damageSourceData, damage = 4 }, 4, { targetEntityId = 9 }) E.tick(1)
  check(#E.projectiles == n1, "proc hits never proc")
end

print("FAILS", FAILS or 0, "LOG", #LOG)
