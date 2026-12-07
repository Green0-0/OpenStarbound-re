-- Offline checks of the projectile and charge traits (/re/traits/re_*.retrait).
-- Run from a directory that has assets.lua (python3 conv.py), mock.lua and weapon_env.lua.
dofile("mock.lua") dofile("weapon_env.lua")

local STAFF = "/items/active/reweapons/ref/re_ref_staff.activeitem"
local GUN = "/items/active/reweapons/ref/re_ref_gun.activeitem"
local SWORD = "/items/active/reweapons/ref/re_ref_sword.activeitem"
local function traits(...)
  local list = {}
  for _, id in ipairs({...}) do list[#list + 1] = { id = id, source = "bound" } end
  return { reTraits = list }
end
local function shoot(E, ticks)
  E.fire = "primary" E.tick(1) E.fire = "none" E.tick(ticks or 1)
end
local function cast(E, hold)
  E.fire = "primary" E.tick(hold or 65) E.fire = "none" E.tick(1)
end

print("== registry")
do
  local E = newWeaponEnv(GUN)
  local n = 0
  for _, id in ipairs({ "re_pierce", "re_swift_shot", "re_slow_shot", "re_ricochet", "re_long_flight", "re_homing_mouse",
      "re_homing_enemy", "re_blast_hit", "re_close_range", "re_long_range", "re_echo_shot", "re_triple_shot", "re_seeker",
      "re_flying_weapon", "re_auto_aim", "re_quick_release", "re_overcharge", "re_charge_guard", "re_charge_focus", "re_charge_store" }) do
    local def = reTraits.get(id)
    check(def ~= nil and def.icon == "/re/traits/icons_projectile/" .. id .. ".png" and #def.description > 10, "trait " .. id)
    if def then n = n + 1 end
  end
  check(reTraits.canAdd("melee", {}, "re_pierce") == false and reTraits.canAdd("gun", {}, "re_pierce") == true, "projectile traits: staff + gun only")
  check(reTraits.canAdd("gun", {}, "re_overcharge") == false and reTraits.canAdd("melee", {}, "re_overcharge") == true
    and reTraits.canAdd("staff", {}, "re_overcharge") == true, "charge traits: melee + staff only")
  uninit()
end

print("== common stats")
do
  local E = newWeaponEnv(GUN, traits("re_pierce", "re_swift_shot", "re_long_flight"))
  shoot(E)
  local p = E.projectiles[1].params
  check(p.pierceCount == 1, "pierce +1", p.pierceCount)
  check(near(p.speed, 220), "speed x2", p.speed)
  check(near(p.timeToLive, 1.8), "lifetime x1.5", p.timeToLive)
  check(near(p.damageSourceData.origin[1], E.projectiles[1].pos[1]) and near(p.damageSourceData.origin[2], E.projectiles[1].pos[2]), "sourceData.origin = firing point")
  uninit()
  E = newWeaponEnv(GUN, traits("re_slow_shot", "re_ricochet"))
  shoot(E)
  p = E.projectiles[1].params
  check(near(p.speed, 55), "speed x0.5", p.speed)
  check(p.bounces == 3 and p.pierceCount == 1 and p.movementSettings.bounceFactor == 1, "ricochet 3 bounces + pierce 1", p.bounces)
  uninit()
end

print("== distance traits")
do
  local E = newWeaponEnv(GUN, traits("re_close_range", "re_long_range"))
  shoot(E)
  local sd = E.projectiles[1].params.damageSourceData
  local a, b = sd.target[1], sd.target[2]
  check(a.type == "distance" and a.base == 0.5 and a.perBlock == -0.05 and a.max == 0.5, "close range entry")
  check(b.type == "distance" and b.perBlock == 0.02 and b.start == 20 and b.max == 0.4, "long range entry")
  uninit()
end

print("== echo / triple")
do
  local E = newWeaponEnv(GUN, traits("re_echo_shot"))
  local w = E.w
  shoot(E)
  check(#E.projectiles == 1 and w.ammo == 7, "echo: one now, one ammo", #E.projectiles)
  local first = E.projectiles[1]
  check(near(first.params.power, 9 * 0.4 * 0.6), "echo: damage -40%", first.params.power)
  E.pos = {80, 60} E.aim = {60, 60}                 -- the holder moves and turns
  E.tick(10)
  check(#E.projectiles == 1, "echo: not before 0.2 s", #E.projectiles)
  E.tick(3)
  check(#E.projectiles == 2, "echo: second after 0.2 s", #E.projectiles)
  local second = E.projectiles[2]
  check(second and near(second.pos[1], first.pos[1]) and near(second.pos[2], first.pos[2])
    and near(second.dir[1], first.dir[1]) and near(second.dir[2], first.dir[2]), "echo: same position and direction after the holder moved")
  check(second and near(second.params.power, 9 * 0.4 * 0.6), "echo: second damage -40%")
  check(w.lastAttack.hitSlots == 2, "echo: hit slots split x2", w.lastAttack.hitSlots)
  -- both hit: energy = the unmodified budget; ammo pickups stay at one
  local n0 = #E.projectiles
  E.hit({ sourceData = first.params.damageSourceData, damage = 2 }) E.tick(1)
  check(near(w.energy, 1.0), "echo: first hit pays half the budget", w.energy)
  E.hit({ sourceData = second.params.damageSourceData, damage = 2 }) E.tick(1)
  check(near(w.energy, 2.0), "echo: both hits = the budget (5/s * 0.4)", w.energy)
  local pickups = 0
  for i = n0 + 1, #E.projectiles do if E.projectiles[i].type == "re_ammopickup" then pickups = pickups + 1 end end
  check(pickups == 1, "echo: one ammo pickup per trigger pull", pickups)
  uninit()

  E = newWeaponEnv(GUN, traits("re_triple_shot"))
  shoot(E)
  check(#E.projectiles == 3 and E.w.ammo == 7, "triple: 3 projectiles, one ammo", #E.projectiles)
  check(near(E.projectiles[1].params.power, 9 * 0.4 * 0.5) and near(E.projectiles[3].params.power, 1.8), "triple: half damage each", E.projectiles[1].params.power)
  local a1 = math.atan(E.projectiles[1].dir[2], E.projectiles[1].dir[1])
  local a2 = math.atan(E.projectiles[2].dir[2], E.projectiles[2].dir[1])
  local a3 = math.atan(E.projectiles[3].dir[2], E.projectiles[3].dir[1])
  check(near(a2 - a1, 0.12, 1e-6) and near(a3 - a2, 0.12, 1e-6), "triple: arc 0.12 rad steps", a2 - a1)
  check(E.w.lastAttack.hitSlots == 3, "triple: hit slots x3", E.w.lastAttack.hitSlots)
  uninit()

  E = newWeaponEnv(GUN, traits("re_triple_shot", "re_echo_shot"))
  shoot(E, 14)
  check(#E.projectiles == 6, "triple x echo: 6 projectiles", #E.projectiles)
  check(near(E.projectiles[1].params.power, 9 * 0.4 * 0.3) and near(E.projectiles[6].params.power, 9 * 0.4 * 0.3), "triple x echo: 30% each", E.projectiles[1].params.power)
  check(E.w.lastAttack.hitSlots == 6 and E.w.ammo == 7, "triple x echo: slots x6, one ammo", E.w.lastAttack.hitSlots)
  uninit()
  E = newWeaponEnv(GUN, traits("re_echo_shot", "re_triple_shot"))
  shoot(E, 14)
  check(#E.projectiles == 6 and near(E.projectiles[6].params.power, 9 * 0.4 * 0.3), "echo x triple (other order): 6 at 30%", #E.projectiles)
  uninit()

  E = newWeaponEnv(STAFF, traits("re_triple_shot"))
  cast(E)
  check(#E.projectiles == 9, "staff fan of 3 x triple = 9", #E.projectiles)
  check(near(E.projectiles[1].params.power, 10 * 1.4 * 1.2 / 3 * 0.5, 1e-4), "staff triple damage", E.projectiles[1].params.power)
  check(E.w.lastAttack.hitSlots == 6, "staff hit slots 2 x3", E.w.lastAttack.hitSlots)
  uninit()
end

print("== behaviours")
do
  local E = newWeaponEnv(GUN, traits("re_homing_enemy", "re_homing_mouse", "re_seeker"))
  shoot(E)
  local p = E.projectiles[1].params
  local rp = p.reProjectile
  check(rp and #rp.behaviors == 3 and rp.behaviors[1].type == "re_home" and rp.behaviors[1].target == "enemy"
    and rp.behaviors[2].target == "aim" and rp.behaviors[3].type == "re_redirect", "behaviours appended", rp and #rp.behaviors)
  check(rp and #rp.scripts == 1 and rp.scripts[1] == "/re/traits/re_homing.proj.lua", "behaviour script listed once", rp and #rp.scripts)
  check(p.pierceCount == 1, "seeker pierce +1", p.pierceCount)
  uninit()
end

print("== homing behaviour (projectile context)")
do
  -- minimal projectile environment around the behaviour
  resetRequire()
  self = {}
  reBehaviors = nil
  local P = { pos = {0, 0}, vel = {40, 0}, enemies = { [7] = {10, 10} } }
  mcontroller = { position = function() return P.pos end, velocity = function() return P.vel end, setVelocity = function(v) P.vel = v end }
  config = { getParameter = function(k, d)
    if k == "reProjectile" then return { scripts = { "/re/traits/re_homing.proj.lua" }, behaviors = { { type = "re_home", target = "enemy", turnRadius = 5, minTurnRate = 4, maxTurnRate = 24, delay = 0.03, range = 22 } } } end
    return d
  end }
  projectile = { sourceEntity = function() return 1 end }
  entity = { id = function() return 99 end }
  world = { entityExists = function(id) return P.enemies[id] ~= nil end, entityPosition = function(id) return P.enemies[id] end,
    entityCanDamage = function() return true end, lineTileCollision = function() return false end,
    distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end,
    entityQuery = function(pos, r) local out = {} for id, p in pairs(P.enemies) do if math.sqrt((p[1]-pos[1])^2 + (p[2]-pos[2])^2) <= r then out[#out+1] = id end end return out end,
    entityType = function() return "monster" end }
  require "/projectiles/re/reprojectile.lua"
  init()
  local maxTurn, minDist, hitTick = 0, 1e9, nil
  for i = 1, 90 do
    local before = math.atan(P.vel[2], P.vel[1])
    update(1 / 60)
    local after = math.atan(P.vel[2], P.vel[1])
    local d = math.abs(after - before) if d > math.pi then d = 2 * math.pi - d end
    if math.sqrt((P.pos[1] - 10)^2 + (P.pos[2] - 10)^2) > 3 then maxTurn = math.max(maxTurn, d) end
    P.pos = { P.pos[1] + P.vel[1] / 60, P.pos[2] + P.vel[2] / 60 }
    local dist = math.sqrt((P.pos[1] - 10)^2 + (P.pos[2] - 10)^2)
    if dist < minDist then minDist = dist end
    if dist < 0.8 and not hitTick then hitTick = i end
  end
  check(near(math.sqrt(P.vel[1]^2 + P.vel[2]^2), 40, 1e-6), "homing keeps the speed")
  check(maxTurn <= 24 / 60 + 1e-6 and maxTurn > 0.05, "homing turn rate is bounded (curves, no snap)", maxTurn)
  check(hitTick ~= nil, "homing reaches an off-axis enemy", minDist)
  -- after hitting it, the enemy is no longer a target (no orbiting around a pierced enemy)
  P.pos, P.vel = {0, 0}, {40, 0}
  hit(7, {})
  local v0 = P.vel
  update(1 / 60) update(1 / 60)
  check(P.vel[2] == 0, "homing ignores an enemy it already hit", P.vel[2])
  -- a stopped projectile is left alone
  P.vel = {0, 0}
  check(pcall(update, 1 / 60) and P.vel[1] == 0, "homing leaves a stopped projectile alone")

  -- a fast shot with the target inside its turning circle does not orbit
  resetRequire() self = {} reBehaviors = nil
  P.pos, P.vel, P.enemies = {0, 0}, {110, 0}, { [8] = {3, -4} }
  require "/projectiles/re/reprojectile.lua"
  init()
  local best = 1e9
  for i = 1, 60 do
    update(1 / 60)
    P.pos = { P.pos[1] + P.vel[1] / 60, P.pos[2] + P.vel[2] / 60 }
    best = math.min(best, math.sqrt((P.pos[1] - 3)^2 + (P.pos[2] + 4)^2))
  end
  check(best < 1.0, "homing does not orbit a target inside the turning circle", best)

  -- re_redirect: the hit only records, the next update points at the closest enemy not hit yet
  resetRequire() self = {} reBehaviors = nil
  P.pos, P.vel, P.enemies = {0, 0}, {110, 0}, { [7] = {1, 0}, [8] = {-6, 8}, [9] = {30, 0} }
  local oldGet = config.getParameter
  config.getParameter = function(k, d)
    if k == "reProjectile" then return { scripts = { "/re/traits/re_homing.proj.lua" }, behaviors = { { type = "re_redirect", range = 20 } } } end
    return d
  end
  require "/projectiles/re/reprojectile.lua"
  init()
  update(1 / 60)
  hit(7, {})
  check(P.vel[1] == 110 and P.vel[2] == 0, "redirect: nothing changes inside the hit callback")
  update(1 / 60)
  check(near(P.vel[1], -66, 1e-6) and near(P.vel[2], 88, 1e-6), "redirect: points at the closest next enemy, keeps the speed", P.vel[1] .. " " .. P.vel[2])
  P.vel = {0, 0}
  hit(8, {})                                        -- final hit: the engine stopped it
  update(1 / 60)
  check(P.vel[1] == 0 and P.vel[2] == 0, "redirect: a stopped projectile stays stopped")
  config.getParameter = oldGet
end

print("== blast")
do
  local E = newWeaponEnv(GUN, traits("re_blast_hit"))
  shoot(E)
  local sd = E.projectiles[1].params.damageSourceData
  E.hit({ sourceData = sd, damage = 3 }, 3, { position = {120, 50}, targetEntityId = 42, damageSourceKind = "standardbullet" }) E.tick(1)
  local blast
  for _, p in ipairs(E.projectiles) do if p.type == "re_traitblast" then blast = p end end
  check(blast ~= nil, "blast spawned on hit")
  if blast then
    local bsd = blast.params.damageSourceData
    check(near(blast.params.power, 3) and near(blast.pos[1], 120), "blast: 100% of the hit at the hit position", blast.params.power)
    check(bsd.noProc == true and bsd.exclude == 42 and bsd.tag == "blast", "blast: noProc, excludes the original target")
    check(blast.params.scale == nil and blast.params.damageKind == "standardbullet", "blast: radius 2.5 = native scale", blast.params.scale)
    local n = #E.projectiles
    E.hit({ sourceData = bsd, damage = 3 }, 3, { position = {121, 50}, targetEntityId = 43 }) E.tick(1)
    local blasts = 0
    for _, p in ipairs(E.projectiles) do if p.type == "re_traitblast" then blasts = blasts + 1 end end
    check(blasts == 1, "blast: no recursion", blasts)
    check(E.w.lastAttack.kind == "basic" and E.w.attackCount == 1, "blast: does not replace the weapon's last attack", E.w.lastAttack.kind)
    local dbg = E.handlers["re.blastHit"]()
    check(dbg.count == 1 and dbg.exclude == 42 and near(dbg.damage, 3), "blast: debug message")
  end
  uninit()
end

print("== flying weapon")
do
  local E = newWeaponEnv(GUN, traits("re_flying_weapon"))
  local w = E.w
  E.aim = {120, 50.25}                              -- 20 blocks to the right of the anchor (100, 50.25)
  E.tick(120)
  local o = w:fireOrigin()
  check(near(o.position[1], 107, 1e-3) and near(o.position[2], 50.25, 1e-3), "flying: 7 blocks out", o.position[1])
  check(o.blocked == false, "flying: origin not blocked")
  check(near(o.aimVector[1], 1, 0.01), "flying: aim direction still holder -> cursor", o.aimVector[1])
  shoot(E)
  check(near(E.projectiles[1].pos[1], 107, 1e-3), "flying: projectile spawns at the weapon", E.projectiles[1].pos[1])
  check(near(E.projectiles[1].params.damageSourceData.origin[1], 107, 1e-3), "flying: distance origin = firing point")
  check(E.anim.reDraw_re_flying_weapon and E.anim.reDraw_re_flying_weapon.seq == 1, "flying: fire cue published")
  E.aim = {104, 50.25} E.tick(1)
  o = w:fireOrigin()
  check(near(o.position[1], 103, 1e-3), "flying: stops 1 block before the cursor (immediately)", o.position[1])
  E.aim = {100.5, 50.25} E.tick(1)
  check(near(w:fireOrigin().position[1], 100, 1e-3), "flying: cursor on the holder = weapon at the holder", w:fireOrigin().position[1])
  -- wall 4 blocks to the right
  world.lineTileCollisionPoint = function(a, b) if b[1] > 104 then return { {104, a[2]}, {104, 50} } end return nil end
  E.aim = {120, 50.25} E.tick(120)
  check(near(w:fireOrigin().position[1], 103.25, 1e-3), "flying: stops 0.75 before a wall", w:fireOrigin().position[1])
  world.lineTileCollisionPoint = function() return nil end
  -- eased flight out: neither instant nor slow
  E.aim = {100.5, 50.25} E.tick(2) E.aim = {120, 50.25} E.tick(1)
  local r1 = w:fireOrigin().position[1] - 100
  E.tick(20)
  local r2 = w:fireOrigin().position[1] - 100
  check(r1 > 0.05 and r1 < 2 and r2 > 6.5, "flying: eased flight out", r1 .. " " .. r2)
  uninit()

  E = newWeaponEnv(GUN, traits("re_flying_weapon", "re_auto_aim"))
  w = E.w
  world.entityQuery = function() return { 7 } end
  world.entityPosition = function(id) if id == 7 then return {100, 62.25} end end
  E.aim = {130, 50}                                 -- the cursor points elsewhere
  E.tick(120)
  o = w:fireOrigin()
  check(near(o.position[1], 100, 1e-3) and near(o.position[2], 50.25 + 7, 1e-3), "flying + auto aim: flies toward the auto target", o.position[2])
  check(o.aimVector[2] > 0.9, "flying + auto aim: fires at the auto target", o.aimVector[2])
  check(E.anim.reDraw_re_auto_aim and E.anim.reDraw_re_auto_aim.entity == 7, "auto aim: target published")
  check(near(w:stat("primaryDamage"), 1.3), "auto aim: primary damage +30%")
  world.entityQuery = function() return {} end
  world.entityExists = function(id) return id ~= 7 end
  E.tick(3)
  o = w:fireOrigin()
  -- the aim swings down from the (now gone) target above instead of snapping
  check(o.aimPosition[2] > 55, "auto aim: turns, does not snap", o.aimPosition[2])
  E.tick(40)
  o = w:fireOrigin()
  check(near(o.aimPosition[1], 110) and near(o.aimPosition[2], 50), "auto aim: fallback straight ahead", o.aimPosition[1])
  check(E.anim.reDraw_re_auto_aim.dir == 1, "auto aim: fallback published")
  uninit()
end

print("== charge traits")
do
  -- partial release
  local E = newWeaponEnv(STAFF, traits("re_quick_release"))
  local w = E.w
  cast(E, 30)                                       -- 0.5 of 1.0 s
  check(w.state == "charged" and #E.projectiles == 3, "partial: released at 50%", w.state)
  check(near(w.lastAttack.damageMultiplier, 1.2 * 0.5, 0.01), "partial: damage proportional to charge", w.lastAttack.damageMultiplier)
  check(near(E.projectiles[1].params.power, 10 * 1.4 * 1.2 * 1.3 / 3 * 0.5, 0.05), "partial: bolt damage", E.projectiles[1].params.power)
  check(near(w.lastAttack.energyMultiplier, (0.4 + 0.5) / 1.4, 0.01), "partial: energy scaled to time spent", w.lastAttack.energyMultiplier)
  E.tick(60)
  E.fire = "primary" E.tick(1) E.fire = "none" E.tick(1)
  check(w.state == "charged" and near(w.lastAttack.damageMultiplier, 1.2 * 0.2, 1e-6), "partial: minimum 20%", w.lastAttack.damageMultiplier)
  E.tick(60)
  cast(E, 65)
  check(near(w.lastAttack.damageMultiplier, 1.2) and near(w.lastAttack.energyMultiplier, 1), "partial: full charge unchanged", w.lastAttack.damageMultiplier)
  uninit()

  -- overcharge
  E = newWeaponEnv(STAFF, traits("re_overcharge"))
  w = E.w
  cast(E, 90)                                       -- 1.5 s: half of the overcharge window
  check(near(w.lastAttack.damageMultiplier, 1.2 * 1.5, 0.03), "overcharge: +50% at 1.5x charge time", w.lastAttack.damageMultiplier)
  check(near(w.lastAttack.energyMultiplier, (1.4 + 0.5) / 1.4, 0.03), "overcharge: energy follows the extra time", w.lastAttack.energyMultiplier)
  E.tick(60)
  local sounds = #E.sounds
  cast(E, 200)                                      -- far beyond the cap
  check(near(w.lastAttack.damageMultiplier, 1.2 * 2, 1e-6), "overcharge: capped at +100%", w.lastAttack.damageMultiplier)
  local full = 0
  for i = sounds + 1, #E.sounds do if E.sounds[i] == "electricfullcharge" then full = full + 1 end end
  check(full == 2, "overcharge: full sound replayed at the cap", full)
  E.tick(60)
  cast(E, 62)
  check(near(w.lastAttack.damageMultiplier, 1.2, 0.06), "overcharge: (almost) nothing right at full", w.lastAttack.damageMultiplier)
  uninit()

  -- guard / focus
  E = newWeaponEnv(STAFF, traits("re_charge_guard", "re_charge_focus"))
  w = E.w
  E.fire = "primary" E.tick(20)
  local eff = E.effects.reWeaponCharge
  check(eff and eff[1].stat == "reDamageTaken" and eff[1].amount == -0.5, "guard: reDamageTaken -0.5 while charging")
  E.damage(5) E.tick(2)
  check(w.state == "charging", "focus: damage does not interrupt", w.state)
  E.tick(50) E.fire = "none" E.tick(1)
  check(w.state == "charged", "focus: charge completes after being hit", w.state)
  check(E.effects.reWeaponCharge == nil, "guard: removed when the charge ends")
  uninit()

  -- stored charge
  E = newWeaponEnv(STAFF, traits("re_charge_store"))
  w = E.w
  E.fire = "primary" E.tick(31) E.fire = "none" E.tick(1)
  check(w.state == "recovery" and #E.projectiles == 0, "store: early release still cancels")
  check(near(E.instance.reStoredCharge, 0.517, 0.02), "store: progress stored in the item", E.instance.reStoredCharge)
  check(E.anim.reDraw_re_charge_store and near(E.anim.reDraw_re_charge_store.stored, 0.517, 0.02), "store: ghost bar data")
  E.tick(30)
  E.fire = "primary" E.tick(1)
  check(w.charge and near(w.charge.progress, 0.517, 0.03), "store: next charge resumes", w.charge and w.charge.progress)
  check(near(E.anim.reCharge.progress, 0.517, 0.03), "store: charge bar starts at the stored progress", E.anim.reCharge.progress)
  E.tick(10) E.damage(5) E.tick(2)
  check(w.state == "recovery" and near(E.instance.reStoredCharge, 0.70, 0.03), "store: kept when interrupted", E.instance.reStoredCharge)
  E.fire = "none" E.tick(40)
  cast(E, 22)
  check(w.state == "charged" and #E.projectiles == 3, "store: 0.7 stored + 0.35 s = full, attack fires", w.state)
  check(E.instance.reStoredCharge == 0 and E.anim.reDraw_re_charge_store == nil, "store: spent by the charged attack", E.instance.reStoredCharge)
  uninit()
  -- survives putting the weapon away
  E = newWeaponEnv(STAFF, { reStoredCharge = 0.4, reTraits = { { id = "re_charge_store", source = "bound" } } })
  E.fire = "primary" E.tick(1)
  check(E.w.charge and near(E.w.charge.progress, 0.4, 0.03), "store: restored from the item", E.w.charge and E.w.charge.progress)
  uninit()

  -- melee
  E = newWeaponEnv(SWORD, traits("re_quick_release", "re_charge_store"))
  w = E.w
  E.fire = "primary" E.tick(30) E.fire = "none" E.tick(1)
  check(w.state == "charged", "sword partial release", w.state)
  check(near(w.lastAttack.damageMultiplier, 1.2 * 0.5 / 0.8, 0.05), "sword partial multiplier", w.lastAttack.damageMultiplier)
  uninit()
end

print("== draw handlers (animation script context)")
do
  resetRequire() re = nil reTraits = nil reDraw = nil reFly = nil self = {}
  local item = ASSETS[STAFF]
  local params = { reTraits = { { id = "re_flying_weapon" }, { id = "re_auto_aim" }, { id = "re_overcharge" }, { id = "re_charge_store" } } }
  config = { getParameter = function(k, d) local v = params[k] if v == nil then v = item[k] end if v == nil then return d end return v end }
  local P = { reEnergy = 20, reEnergyMax = 120, reCost = 40, reAmmo = 0, reAmmoMax = 0, reDeny = 0, reBusy = false,
              reDraw_re_flying_weapon = { seq = 0, mode = "idle" }, reDraw_re_charge_store = { stored = 0.5 } }
  animationConfig = { animationParameter = function(k) return P[k] end }
  local D, L = {}, {}
  localAnimator = { clearDrawables = function() D = {} end, clearLightSources = function() L = {} end,
    addDrawable = function(d, layer)
      assert(type(d) == "table" and type(layer) == "string")
      if d.image then assert(type(d.image) == "string") assert(d.position) end
      if d.color then for i = 1, #d.color do assert(math.type(d.color[i]) == "integer", "non-integer colour") end end
      d.layer = layer D[#D+1] = d
    end,
    addLightSource = function(l) for i = 1, 3 do assert(math.type(l.color[i]) == "integer", "non-integer light") end L[#L+1] = l end }
  local aim = {120, 50.25}
  activeItemAnimation = { ownerPosition = function() return {100, 50} end, ownerAimPosition = function() return aim end, ownerFacingDirection = function() return 1 end, ownerArmAngle = function() return 0 end, handPosition = function(o) return o end }
  local wall = nil
  world = { mainPlayer = function() return 1 end, distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end,
    lineTileCollisionPoint = function(a, b) if wall and b[1] > wall then return { {wall, a[2]}, {wall, 50} } end return nil end,
    entityExists = function(id) return id == 7 end, entityPosition = function(id) if id == 7 then return {100, 62.25} end end }
  entity = { id = function() return 1 end }
  root.imageSize = function(path) return {23, 64} end
  item.reWeapon.sprite = "/items/active/weapons/staff/teslastaff/teslastaff.png"
  require "/items/active/reweapons/reweaponanimation.lua"
  init()
  check(#self.handlers == 4, "4 draw handlers loaded", #self.handlers)
  local function find(pred) for _, d in ipairs(D) do if pred(d) then return d end end end
  local function sprite() return find(function(d) return d.image == item.reWeapon.sprite end) end
  for i = 1, 120 do update(1/60) end
  local s = sprite()
  check(s and near(s.position[1], 107, 0.01) and math.abs(s.position[2] - 50.25) < 0.1 and s.layer == "Player+1", "flying: sprite drawn 7 blocks out", s and s.position[1])
  check(s and s.mirrored == false and s.rotation < 0, "flying: staff upright, leaning into the aim")
  local ghost = find(function(d) return d.poly and d.layer == "Overlay" and near(d.poly[2][1] - d.poly[1][1], 36 * 0.125 * 0.5) end)
  check(ghost ~= nil, "store: ghost bar shows the stored half")
  -- cursor jumps close: the drawn weapon eases back instead of snapping
  aim = {103, 50.25}
  update(1/60)
  local x1 = sprite().position[1]
  for i = 1, 40 do update(1/60) end
  check(x1 < 107 and x1 > 103 and near(sprite().position[1], 102, 0.01), "flying: eased return", x1)
  -- a wall is a hard limit for the drawn weapon too
  aim = {120, 50.25}
  for i = 1, 60 do update(1/60) end
  wall = 104 update(1/60)
  check(sprite().position[1] <= 103.25 + 1e-6, "flying: never drawn inside a wall", sprite().position[1])
  wall = nil
  -- recoil kick + light on a shot
  for i = 1, 60 do update(1/60) end
  P.reDraw_re_flying_weapon = { seq = 1, mode = "idle" }
  update(1/60)
  check(sprite().position[1] < 106.9 and #L >= 1, "flying: recoil kick and flash on fire", sprite().position[1])
  -- auto aim target replaces the cursor and gets a reticle
  P.reDraw_re_auto_aim = { entity = 7 }
  for i = 1, 120 do update(1/60) end
  s = sprite()
  check(near(s.position[1], 100, 0.01) and s.position[2] > 57, "flying + auto aim: drawn toward the auto target", s.position[2])
  local brackets = 0
  for _, d in ipairs(D) do if d.poly and d.layer == "Overlay" and d.color and d.color[1] == 255 and d.color[2] == 96 then brackets = brackets + 1 end end
  check(brackets == 8, "auto aim: reticle of 4 corner brackets", brackets)
  -- overcharge cue
  P.reCharge = { seq = 1, state = "charging", progress = 0, duration = 1.0, over = 0 }
  for i = 1, 58 do update(1/60) end
  local over = find(function(d) return d.layer == "Overlay+1" end)
  check(over == nil, "overcharge: nothing before the bar is full")
  for i = 1, 32 do update(1/60) end               -- 1.5 s: half of the window
  over = find(function(d) return d.layer == "Overlay+1" end)
  check(over and near(over.poly[2][1] - over.poly[1][1], 36 * 0.125 * 0.5, 0.1), "overcharge: second fill at half", over and (over.poly[2][1] - over.poly[1][1]))
  check(find(function(d) return d.poly and d.layer == "Overlay" and d.color and d.color[1] == 120 end) == nil, "store: ghost hidden while charging")
  for i = 1, 40 do update(1/60) end
  local n = 0 for _, d in ipairs(D) do if d.layer == "Overlay+1" then n = n + 1 end end
  check(n == 6, "overcharge: full fill + flash + rim at the cap", n)
  P.reCharge = { seq = 2, state = "release", progress = 1, duration = 1.0, over = 1.2 }
  update(1/60)
  n = 0 for _, d in ipairs(D) do if d.layer == "Overlay+1" then n = n + 1 end end
  check(n == 1, "overcharge: release burst", n)
  for i = 1, 20 do update(1/60) end
  n = 0 for _, d in ipairs(D) do if d.layer == "Overlay+1" then n = n + 1 end end
  check(n == 0, "overcharge: gone after the release", n)
end

print("FAILS", FAILS or 0, "LOG", #LOG)
