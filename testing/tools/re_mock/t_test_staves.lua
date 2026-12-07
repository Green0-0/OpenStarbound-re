-- Offline checks of the four test staves (abilities/staff/{spellcast,icefield,emberring,updraft,
-- tentacleunleash}.lua, projectiles/re/staff/re_staffbehaviors.lua). Run: python3 conv.py; lua t_test_staves.lua
dofile("mock.lua") dofile("weapon_env.lua")
local function charge(E, ticks) E.fire = "primary" E.tick(ticks) E.fire = "none" E.tick(1) end
local D = "/items/active/reweapons/test/staff/"

print("== ice staff")
local E = newWeaponEnv(D .. "re_test_icestaff.activeitem")
local w = E.w
check(w.energyMax == 100 and w.abilities.charged and w.abilities.secondary, "abilities built")
print("   tooltip:", E.config.tooltipFields.primaryLabel, "|", E.config.tooltipFields.secondaryLabel)
E.fire = "primary" E.tick(1)
check(w.state == "charging" and E.states.charge == "charge", "charging", w.state)
E.tick(30) E.fire = "none" E.tick(1)
check(#E.projectiles == 0 and w.state == "recovery", "early release = nothing")
E.tick(20)
charge(E, 58)
check(w.state == "charged" and #E.projectiles == 1 and E.projectiles[1].type == "re_iciclewave", "icicle wave cast", #E.projectiles)
check(near(E.projectiles[1].params.power, 10 * 1.3 * 1.2, 1e-6), "wave damage 15.6", E.projectiles[1].params.power)
local p = E.projectiles[1]
print("   origin", p.pos[1] - E.pos[1], p.pos[2] - E.pos[2], "dir", p.dir[1], p.dir[2])
check(p.pos[1] - E.pos[1] > 1.5 and math.abs(p.pos[2] - E.pos[2]) < 0.6, "origin at the rotated orb (forward of the hand)")
E.hit({ sourceData = p.params.damageSourceData, damage = 15.6 }) E.tick(1)
check(near(w.energy, 6.5), "energy 6.5 per cast", w.energy)
E.tick(40)
check(w.state == "idle", "back to idle", w.state)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(3)
check(#E.projectiles == 1 and near(w.energy, 6.5), "field refused without energy")
w:setEnergy(100) E.tick(20)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(12)
check(#E.projectiles == 2 and E.projectiles[2].type == "re_icefield", "ice field spawned", #E.projectiles)
local f = E.projectiles[2]
check(near(w.energy, 40) and near(f.params.timeToLive, 6) and f.params.power == 0, "cost 60, ttl 6", w.energy)
check(near(f.pos[1], E.pos[1]) and near(f.pos[2], E.pos[2]), "field at the caster")
E.tick(60) check(w.state == "idle", "idle after swing", w.state)
uninit()

print("== fire staff")
E = newWeaponEnv(D .. "re_test_firestaff.activeitem") w = E.w
charge(E, 76)
check(#E.projectiles == 1 and E.projectiles[1].type == "re_flarebomb", "flare bomb", #E.projectiles)
check(near(E.projectiles[1].params.power, 19.2 * 0.4, 1e-6), "bomb direct damage 7.68", E.projectiles[1].params.power)
local sd = E.projectiles[1].params.damageSourceData
E.hit({ sourceData = sd, damage = 7.68 }) E.hit({ sourceData = sd, damage = 11.52 }) E.hit({ sourceData = sd, damage = 11.52 }) E.tick(1)
check(near(w.energy, 8), "energy 2 slots x 4", w.energy)
w:setEnergy(100) E.tick(60)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(10)
local r = E.projectiles[2]
check(r and r.type == "re_emberring" and near(r.params.power, 9) and near(w.energy, 65), "ember ring 9 dmg cost 35", r and r.params.power)
local rsd = r.params.damageSourceData
check(rsd.kind == "secondary" and rsd.target[1].type == "distance" and rsd.onHit[1].type == "dot" and rsd.tag == "emberring", "ring sourceData target/onHit")
E.hit({ sourceData = rsd, damage = 14 }) E.tick(1)
check(near(w.energy, 65), "secondary grants no energy", w.energy)
uninit()

print("== wind staff")
E = newWeaponEnv(D .. "re_test_windstaff.activeitem") w = E.w
charge(E, 70)
check(#E.projectiles == 1 and E.projectiles[1].type == "re_hurricane" and near(E.projectiles[1].params.power, 3.0, 1e-5), "hurricane tick 3.0", E.projectiles[1].params.power)
sd = E.projectiles[1].params.damageSourceData
for i = 1, 8 do E.hit({ sourceData = sd, damage = 3 }) end E.tick(1)
check(near(w.energy, 7.5), "6 ticks pay 7.5", w.energy)
w:setEnergy(90) E.tick(60)
E.onGround = false E.tick(2)
w.airChargeUsed = true
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(3)
check(E.projectiles[2] and E.projectiles[2].type == "re_updraft" and near(w.energy, 60), "updraft", w.energy)
check(E.projectiles[2].dir[2] == 1 and near(E.projectiles[2].pos[2], E.pos[2] - 2), "gust points up from the feet")
check(w.airChargeUsed == false, "air charge refreshed")
check(E.yvel == 50, "launch speed", E.yvel)
uninit()

print("== tentacle staff")
E = newWeaponEnv(D .. "re_test_tentaclestaff.activeitem") w = E.w
charge(E, 46)
check(#E.projectiles == 5 and E.projectiles[1].type == "re_tendril", "5 tendrils", #E.projectiles)
check(near(E.projectiles[3].params.power, 12.6 / 5, 1e-6), "pellet 2.52", E.projectiles[3].params.power)
local a1 = math.atan(E.projectiles[1].dir[2], E.projectiles[1].dir[1])
local a5 = math.atan(E.projectiles[5].dir[2], E.projectiles[5].dir[1])
check(near(a5 - a1, 0.36, 1e-6), "spread 0.36 rad", a5 - a1)
w:setEnergy(120) E.tick(60)
E.ground = nil
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(3)
check(#E.projectiles == 5 and near(w.energy, 120), "no ground: refused, energy kept", w.energy)
E.ground = 47.5 E.aim = { 130, 60 }
E.tick(30)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(8)
local t = E.projectiles[6]
check(t and t.type == "re_tentacle" and near(w.energy, 70), "tentacle spawned, cost 50", #E.projectiles)
print("   tentacle at", t and t.pos[1], t and t.pos[2], "ttl", t and t.params.timeToLive)
check(t.pos[2] == 47.5 and t.pos[1] < E.pos[1] + 14.01 and t.pos[1] > E.pos[1] + 12, "snapped to ground, clamped to range 14")
check(near(t.params.timeToLive, 3.4, 1e-6) and near(t.params.power, 3), "ttl 0.2 + 3 + 0.2, tick 3", t.params.timeToLive)
check(#E.projectiles == 6, "stab delayed")
E.tick(8)
local s = E.projectiles[7]
check(s and s.type == "re_tentaclestab" and near(s.params.power, 12) and s.dir[2] == 1, "stab 12 after the delay", #E.projectiles)
check(s.params.damageSourceData.attack == t.params.damageSourceData.attack, "same attack")
uninit()

-- ------------------------------------------------------------------ projectile behaviours
print("== behaviours")
resetRequire() re = nil self = {} reBehaviors = nil
local V = { scale = 1.5, pos = {10, 5}, vel = {3, 0}, ttl = 0.5, sent = {} }
local cfgs = { reProjectile = { scripts = { "/projectiles/re/staff/re_staffbehaviors.lua" }, behaviors = {
  { type = "grow", from = 0.4, to = 1.3, time = "life", ease = "linear" },
  { type = "fieldEffect", effect = "re_icefield", radius = 7, interval = 0.2, duration = 0.6 },
  { type = "anchor" } } } }
config = { getParameter = function(k, d) return cfgs[k] or d end }
projectile = { sourceEntity = function() return 1 end, scale = function() return V.scale end, setScale = function(s) V.scale = s end,
  timeToLive = function() return V.ttl end, die = function() V.died = true end }
mcontroller = { position = function() return V.pos end, velocity = function() return V.vel end,
  setVelocity = function(v) V.vel = v end, setPosition = function(p) V.pos = p end }
entity = { id = function() return 99 end }
world = { entityExists = function() return true end, entityCanDamage = function(a, b) return b ~= 3 end,
  entityPosition = function(id) return {10, 5} end, lineTileCollision = function() return false end,
  distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end,
  entityQuery = function(pos, radius) V.queryRadius = radius return {2, 3} end,
  sendEntityMessage = function(id, msg, a, b, c) V.sent[#V.sent+1] = { id, msg, a, b, c } end }
require "/projectiles/re/reprojectile.lua"
init()
check(near(V.scale, 1.5 * 0.4), "grow starts at base * from", V.scale)
check(V.vel[1] == 0, "anchor stops the projectile")
V.pos = {11, 5}
for i = 1, 15 do update(1/60) end
check(near(V.scale, 1.5 * (0.4 + 0.9 * 0.5), 0.02), "grow half way after half the life", V.scale)
check(V.pos[1] == 10, "anchor pins the position")
check(#V.sent == 2 and V.sent[1][1] == 2 and V.sent[1][2] == "applyStatusEffect" and V.sent[1][3] == "re_icefield" and V.sent[1][4] == 0.6 and V.sent[1][5] == 1, "fieldEffect: enemies only, twice in 0.25 s", #V.sent)
check(V.queryRadius > 7 * 1.5 * 0.4 and V.queryRadius <= 7 * V.scale + 1e-6, "field radius follows the (growing) scale", V.queryRadius)
for i = 1, 30 do update(1/60) end
check(near(V.scale, 1.5 * 1.3, 1e-6), "grow ends at base * to", V.scale)
print("FAILS", FAILS or 0, "LOG", #LOG)
