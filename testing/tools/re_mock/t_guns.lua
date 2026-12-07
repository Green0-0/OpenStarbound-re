-- Offline checks of the test guns (gunfire / ricochetmark / overclock / blastjump /
-- magrecall), the ammo pickup script and the ammo HUD rows.
--   cd testing/tools/re_mock && python3 conv.py && lua t_guns.lua
dofile("mock.lua") dofile("weapon_env.lua")
local GUN = "/items/active/reweapons/test/gun/"
local function shots(E, t) local n = 0 for _, p in ipairs(E.projectiles) do if p.type == t then n = n + 1 end end return n end
local function lastOf(E, t) for i = #E.projectiles, 1, -1 do if E.projectiles[i].type == t then return E.projectiles[i] end end end
-- the test guns take most sounds from their .animation file, which the mock does not load
local baseEnv = newWeaponEnv
function newWeaponEnv(...)
  local E = baseEnv(...)
  animator.hasSound = function() return true end
  return E
end
local function sounds(E, name) local n = 0 for _, s in ipairs(E.sounds) do if s == name then n = n + 1 end end return n end

print("== pistol")
local E = newWeaponEnv(GUN .. "re_test_pistol.activeitem")
local w = E.w
check(w.ammo == 8 and w.ammoMax == 8 and w.energyMax == 60, "pistol gauges", w.ammo)
E.fire = "primary" E.tick(1)
check(shots(E, "re_gunbullet") == 1 and w.ammo == 7 and w.state == "attack", "shot on the press tick")
check(near(E.projectiles[1].params.power, 9.5 * 0.34, 1e-6), "damage per shot", E.projectiles[1].params.power)
E.tick(40)
check(shots(E, "re_gunbullet") == 1, "semi-auto: holding does not repeat", shots(E, "re_gunbullet"))
E.fire = "none" E.tick(5)
-- two fast clicks: the second is buffered and fires when the cycle ends
E.fire = "primary" E.tick(2) E.fire = "none" E.tick(4) E.fire = "primary" E.tick(2) E.fire = "none"
check(shots(E, "re_gunbullet") == 2, "click 1 fired")
E.tick(18)
check(shots(E, "re_gunbullet") == 3 and w.ammo == 5, "click during the cycle is buffered", shots(E, "re_gunbullet"))
E.tick(40)
-- hit -> one pickup of 1, kill -> 2
local sd = E.projectiles[1].params.damageSourceData
E.hit({ sourceData = sd, damage = 3 }) E.tick(1)
local pk = lastOf(E, "re_ammopickup")
check(pk and pk.params.reAmount == 1 and near(w.energy, 5 * 0.34), "hit: 1 round pickup + energy", w.energy)
E.hit({ sourceData = E.projectiles[2].params.damageSourceData, damage = 3 }, nil, { killed = true }) E.tick(1)
check(lastOf(E, "re_ammopickup").params.reAmount == 2, "kill: bonus round", lastOf(E, "re_ammopickup").params.reAmount)
local np = shots(E, "re_ammopickup")
E.hit({ sourceData = sd, damage = 3 }) E.tick(1)
check(shots(E, "re_ammopickup") == np, "one pickup per shot (maxPerAttack)")
-- dry fire
w:setAmmo(0) local n0 = shots(E, "re_gunbullet") local a0 = w.attackCount
E.fire = "primary" E.tick(3) E.fire = "none" E.tick(20)
check(shots(E, "re_gunbullet") == n0 and w.attackCount == a0 and w.state == "idle" and sounds(E, "empty") == 1, "dry fire: click, no shot, idle", sounds(E, "empty"))
E.fire = "primary" E.tick(3) E.fire = "none" E.tick(20)
check(sounds(E, "empty") == 2, "dry fire clicks on every press")
E.tick(60 * 3)
check(w.ammo >= 1 and w.ammo <= 2, "reserve trickles in after 3 s", w.ammo)
E.tick(60 * 4)
check(w.ammo == 2, "reserve stops at upTo", w.ammo)
-- ricochet mark
w:setEnergy(60)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(1)
local dart = lastOf(E, "re_gunmarkdart")
check(dart and near(w.energy, 30) and near(dart.params.power, 2), "mark dart: cost 30, token damage")
local dsd = dart.params.damageSourceData
check(dsd.tag == "re_mark" and dsd.onHit and dsd.onHit[1].effect == "re_ricochetmark" and dsd.onHit[1].duration == 8 and dsd.slot == "secondary", "dart sourceData")
E.tick(30)
E.hit({ sourceData = dsd, damage = 2 }, nil, { targetEntityId = 7 }) E.tick(1)
local mark = w.abilities.secondary.marks[7]
check(mark and mark.charges == 6 and E.anim.reDraw_ricochetmark and #E.anim.reDraw_ricochetmark.marks == 1, "target marked + draw data")
check(near(w.energy, 30), "dart hit grants no energy", w.energy)
-- a primary hit on the marked target ricochets to the nearest other enemy
world.entityQuery = function() return { 7, 9 } end
world.entityPosition = function(id) return id == 9 and {115, 50} or {105, 50} end
w:setAmmo(8) E.fire = "primary" E.tick(1) E.fire = "none" E.tick(30)
local shot = lastOf(E, "re_gunbullet")
E.hit({ sourceData = shot.params.damageSourceData, damage = 4 }, nil, { targetEntityId = 7 }) E.tick(1)
local ric = lastOf(E, "re_gunricochet")
check(ric and near(ric.params.power, 3) and ric.params.damageSourceData.noProc == true and ric.params.damageSourceData.exclude == 7, "ricochet 75%, noProc, excludes the marked target", ric and ric.params.power)
check(ric and near(ric.dir[1], 1) and near(ric.pos[1], 105), "ricochet flies from the hit to the next enemy")
check(w.abilities.secondary.marks[7].charges == 5, "ricochet uses a charge")
local e0, r0 = w.energy, shots(E, "re_gunricochet")
E.hit({ sourceData = ric.params.damageSourceData, damage = 3 }, nil, { targetEntityId = 9 }) E.tick(1)
check(near(w.energy, e0) and shots(E, "re_gunricochet") == r0, "ricochet hit: no energy, no chain")
E.hit({ sourceData = shot.params.damageSourceData, damage = 4 }, nil, { targetEntityId = 9 }) E.tick(1)
check(shots(E, "re_gunricochet") == r0, "unmarked target: no ricochet")
E.tick(60 * 9)
check(w.abilities.secondary.marks[7] == nil and E.anim.reDraw_ricochetmark == nil, "mark expires")
uninit()

print("== assault rifle")
E = newWeaponEnv(GUN .. "re_test_assaultrifle.activeitem")
w = E.w
check(w.ammoMax == 30 and w.energyMax == 100, "rifle gauges")
E.fire = "primary" E.tick(60)
local fired = shots(E, "re_gunrifleround")
check(fired >= 9 and fired <= 10 and w.ammo == 30 - fired, "auto fire ~9.1 rounds/s", fired)
check(near(E.projectiles[1].params.power, 10.5 * 0.11, 1e-6), "damage per round", E.projectiles[1].params.power)
local fireAb = w.abilities.basic
check(near(fireAb.bloom, 0.085, 0.012), "bloom builds to its cap", fireAb.bloom)
E.fire = "none" E.tick(40)
check(fireAb.bloom == 0, "bloom recovers", fireAb.bloom)
-- ammo return: every 3rd hit drops a 3-round pickup
for i = 1, 2 do E.hit({ sourceData = E.projectiles[i].params.damageSourceData, damage = 1 }) end E.tick(1)
check(shots(E, "re_ammopickup") == 0, "2 hits: banked, no pickup yet")
E.hit({ sourceData = E.projectiles[3].params.damageSourceData, damage = 1 }) E.tick(1)
check(shots(E, "re_ammopickup") == 1 and lastOf(E, "re_ammopickup").params.reAmount == 3, "3rd hit: one 3-round pickup")
check(near(w.energy, 3 * 0.55, 1e-6), "energy per hit 0.55", w.energy)
-- overclock
w:setEnergy(100) w:setAmmo(30)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(20)
local oc = w.abilities.secondary
check(near(w.energy, 50) and oc.phase == "hot" and w:hasStatModifier("overclock") and near(w:stat("attackSpeed"), 1.6), "overclock: cost 50, +60% fire rate", w:stat("attackSpeed"))
check(E.anim.reDraw_overclock and E.anim.reDraw_overclock.state == "hot", "overclock draw data")
local before = #E.projectiles
E.fire = "primary" E.tick(60) E.fire = "none"
local hot = #E.projectiles - before
check(hot >= 14 and hot <= 15, "overclocked ~14.5 rounds/s", hot)
local hp = E.projectiles[#E.projectiles]
check(hp.type == "re_gunrifleroundhot" and hp.params.pierceCount == 1, "hot rounds pierce +1", hp.params.pierceCount)
local eBefore = w.energy
E.hit({ sourceData = hp.params.damageSourceData, damage = 1 }) E.tick(1)
check(near(w.energy, eBefore), "no energy from hits while overclocked", w.energy - eBefore)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(2)
check(near(w.energy, eBefore), "cannot restart while hot")
E.tick(60 * 3)
check(oc.phase == "vent" and not w:hasStatModifier("overclock") and near(w:stat("attackSpeed"), 1), "vent phase after 4 s", oc.phase)
before = #E.projectiles
E.fire = "primary" E.tick(20)
check(#E.projectiles == before, "cannot fire while venting")
E.tick(60)
check(oc.phase == nil and #E.projectiles > before, "fires again after the vent (trigger still held)", #E.projectiles - before)
E.fire = "none" E.tick(10)
-- runs dry while held: one click, then pickups resume the fire
w:setAmmo(2) local clicks = sounds(E, "empty")
E.fire = "primary" E.tick(40)
check(w.ammo == 0 and sounds(E, "empty") == clicks + 1, "auto runs dry: exactly one click", sounds(E, "empty") - clicks)
before = #E.projectiles
check(E.handlers["re.ammoNeed"]() == 30, "re.ammoNeed")
check(E.handlers["re.ammoPickup"](nil, true, w.uid, 3) == 3, "pickup accepted")
E.tick(5)
check(#E.projectiles > before, "held trigger resumes when ammo arrives")
E.fire = "none" E.tick(5)
w:setAmmo(29)
check(E.handlers["re.ammoPickup"](nil, true, w.uid, 3) == 1 and w.ammo == 30, "a stack that does not fit is taken partially")
check(E.handlers["re.ammoNeed"]() == 0 and E.handlers["re.ammoPickup"](nil, true, w.uid, 1) == 0, "full gun refuses")
uninit()

print("== shotgun")
E = newWeaponEnv(GUN .. "re_test_shotgun.activeitem")
w = E.w
E.fire = "primary" E.tick(1) E.fire = "none"
check(shots(E, "re_gunpellet") == 8 and w.ammo == 5, "8 pellets, 1 shell")
local p1, p8 = E.projectiles[1], E.projectiles[8]
check(near(p1.params.power, 11 * 0.9 / 8, 1e-6), "pellet damage", p1.params.power)
local a1, a8 = math.atan(p1.dir[2], p1.dir[1]), math.atan(p8.dir[2], p8.dir[1])
check(near(a8 - a1, 0.30, 1e-6), "fan arc 0.30 rad", a8 - a1)
local t = p1.params.damageSourceData.target
check(t and t[1].type == "distance" and t[1].base == 0.4, "distance modifier in sourceData")
check(p1.params.speed >= 72 and p1.params.speed <= 96 and p1.params.knockback == 22, "pellet speed range / knockback", p1.params.speed)
E.tick(60)
local psd = p1.params.damageSourceData
E.hit({ sourceData = psd, damage = 1 }) E.hit({ sourceData = psd, damage = 1 }) E.tick(1)
check(shots(E, "re_ammopickup") == 0, "2 pellets: no shell back")
check(near(w.energy, 2 * 4.5 / 4), "energy per pellet hit 1.125", w.energy)
E.hit({ sourceData = psd, damage = 1 }) E.tick(1)
check(shots(E, "re_ammopickup") == 1, "3rd pellet: the shell comes back")
for i = 1, 5 do E.hit({ sourceData = psd, damage = 1 }) end E.tick(1)
check(shots(E, "re_ammopickup") == 1 and near(w.energy, 4.5), "8 pellets: still one pickup, energy capped at 4 slots", w.energy)
E.fire = "primary" E.tick(1) E.fire = "none" E.tick(60)
E.hit({ sourceData = E.projectiles[#E.projectiles].params.damageSourceData, damage = 1 }, nil, { killed = true }) E.tick(1)
check(shots(E, "re_ammopickup") == 2, "a kill returns the shell even with one pellet")
-- blast jump: aim down-right -> launched up-left
w:setEnergy(70) E.aim = { 104, 46 } E.onGround = false E.setVel = 0
local nproj = #E.projectiles
E.fire = "alt" E.tick(1)
check(near(w.energy, 35) and E.setVel == 1, "blast: cost 35, one velocity set")
local inv = 1 / math.sqrt(32)
check(near(E.vel[1], -4 * inv * 46, 0.5) and near(E.vel[2], 4 * inv * 46, 0.5), "launched opposite to the aim at 46", E.vel[1] .. "," .. E.vel[2])
check(#E.ownerSources == 1 and #E.ownerSources[1].poly == 6 and near(E.ownerSources[1].damage, 9), "blast cone damage source", #E.ownerSources)
local kb = E.ownerSources[1].knockback
check(type(kb) == "table" and kb[1] > 0 and kb[2] < 0, "knockback along the aim")
check(#E.projectiles == nproj and w.ammo == 4, "blast uses no ammo and no projectile")
E.fire = "none" E.tick(6)
check(#E.ownerSources == 0, "cone is gone after its active time", #E.ownerSources)
E.tick(30)
check(w.state == "idle", "idle after the blast")
-- grounded forward blast gets lift
E.aim = { 110, 50 } E.onGround = true
E.fire = "alt" E.tick(1) E.fire = "none"
check(near(E.vel[1], -46, 0.5) and near(E.vel[2], 9, 0.01) and near(w.energy, 0), "grounded blast: minLift", E.vel[2])
E.tick(30)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(5)
check(sounds(E, "deny") == 1, "no energy: refused with the deny sound")
uninit()

print("== sniper")
E = newWeaponEnv(GUN .. "re_test_sniperrifle.activeitem")
w = E.w
E.fire = "primary" E.tick(1) E.fire = "none" E.tick(90)
local sp = lastOf(E, "re_gunsniperround")
check(sp and near(sp.params.power, 12 * 1.3, 1e-6) and w.ammo == 3, "sniper damage 15.6", sp and sp.params.power)
for i = 1, 4 do E.hit({ sourceData = sp.params.damageSourceData, damage = 15 }, nil, { targetEntityId = 10 + i }) end E.tick(1)
check(shots(E, "re_ammopickup") == 3 and near(w.energy, 6.5), "pierced line: up to 3 rounds back, energy once", shots(E, "re_ammopickup"))
w:setEnergy(60)
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(20)
check(near(w.energy, 60) and sounds(E, "deny") == 1, "recall with no pickups is refunded", w.energy)
local sent = {}
world.entityQuery = function() return { 501, 502, 503 } end
world.entityName = function(id) return id ~= 503 and "re_ammopickup" or "other" end
world.sendEntityMessage = function(id, msg, a) sent[#sent + 1] = { id, msg, a } return { finished = function() return true end, succeeded = function() return true end, result = function() return true end } end
E.fire = "alt" E.tick(1) E.fire = "none" E.tick(30)
check(#sent == 2 and sent[1][2] == "re.pickupRecall" and sent[1][3] == 1 and near(w.energy, 40), "recall messages the owner's pickups, cost 20", #sent)
check(E.anim.reDraw_magrecall and E.anim.reDraw_magrecall.count == 2, "recall draw data")
uninit()

-- ------------------------------------------------------------------ ammo pickup script
print("== pickup")
local function promise(v) return { finished = function() return true end, succeeded = function() return v ~= nil end, result = function() return v end } end
-- a tiny world: flat ground at y = 0, gravity, one owner; returns the sim table
local function newPickup(ownerPos, params, siblings)
  resetRequire() re = nil self = {}
  local S = { pos = {0, 1}, vel = {0, 0}, ghost = false, ttl = 20, dead = false, need = 1, delivered = {}, accept = nil, handlers = {}, scale = 1,
              ownerPos = ownerPos, bounce = 0.3, flashes = 0, absorbed = {} }
  config = { getParameter = function(k, d) local v = params[k] if v == nil then return d end return v end }
  projectile = { sourceEntity = function() return 1 end, die = function() S.dead = true end, setTimeToLive = function(v) S.ttl = v end,
                 timeToLive = function() return S.ttl end, setScale = function(v) S.scale = v end, processAction = function() S.flashes = S.flashes + 1 end }
  entity = { id = function() return 100 end }
  message = { setHandler = function(n, f) S.handlers[n] = f end }
  mcontroller = {
    position = function() return { S.pos[1], S.pos[2] } end, velocity = function() return { S.vel[1], S.vel[2] } end,
    setVelocity = function(v) S.vel = { v[1], v[2] } end, setXVelocity = function(x) S.vel[1] = x end, setPosition = function(p) S.pos = { p[1], p[2] } end,
    collisionPoly = function() return {{-0.25, -0.375}, {0.25, -0.375}, {0.25, 0.25}, {-0.25, 0.25}} end,
    onGround = function() return not S.ghost and S.pos[2] <= 0.376 end,
    applyParameters = function(p) if p.collisionEnabled ~= nil then S.ghost = not p.collisionEnabled end if p.bounceFactor then S.bounce = p.bounceFactor end end
  }
  world = {
    entityExists = function(id) return id == 1 end, entityPosition = function() return S.ownerPos end,
    distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end,
    polyCollision = function(poly, pos) return pos[2] < 0.375 end,
    resolvePolyCollision = function(poly, pos) return { pos[1], 0.375 } end,
    entityQuery = function() local ids = {} for id in pairs(siblings or {}) do ids[#ids + 1] = id end table.sort(ids) return ids end,
    entityName = function(id) return "re_ammopickup" end,
    sendEntityMessage = function(id, msg, a, b)
      if msg == "re.ammoNeed" then return promise(S.need) end
      if msg == "re.ammoPickup" then S.delivered[#S.delivered + 1] = { a, b } local v = S.accept if v == nil then v = b end return promise(v) end
      if msg == "re.pickupInfo" then return promise(siblings[id]) end
      if msg == "re.pickupAbsorb" then S.absorbed[#S.absorbed + 1] = { id, a } return promise(a) end
      return promise(nil)
    end
  }
  require "/projectiles/re/reammopickup.lua"
  init()
  function S.step(n)
    for i = 1, n do
      if S.dead then return end
      update(1 / 60)
      if not S.ghost then S.vel[2] = S.vel[2] - 64 / 60 end
      S.pos[1] = S.pos[1] + S.vel[1] / 60 S.pos[2] = S.pos[2] + S.vel[2] / 60
      if not S.ghost and S.pos[2] < 0.375 then S.pos[2] = 0.375 S.vel[2] = -S.vel[2] * S.bounce if math.abs(S.vel[2]) < 0.8 then S.vel[2] = 0 end end
    end
  end
  return S
end

-- owner far away (12 blocks): pops, settles, stays
local S = newPickup({ 12, 2 }, { reOwner = 1, reWeapon = "uid", reAmount = 1 })
check(S.vel[2] >= 9 and S.vel[2] <= 14 and S.vel[1] > -1.01, "pops up, biased toward the owner", S.vel[1] .. "," .. S.vel[2])
local top = 0
for i = 1, 150 do S.step(1) top = math.max(top, S.pos[2]) end
check(top > 1.5 and top < 3.2, "small arc", top)
check(self.state == "rest" and S.vel[1] == 0 and S.vel[2] == 0 and near(S.pos[2], 0.375), "settles on the ground and lies still", self.state)
local restX = S.pos[1]
S.step(240)
check(self.state == "rest" and S.pos[1] == restX and #S.delivered == 0 and not S.dead, "outside the magnet radius: stays", S.pos[1])
check(S.handlers["re.pickupInfo"]().state == "rest" and S.handlers["re.pickupInfo"]().amount == 1, "re.pickupInfo")
-- the owner walks into the radius: it flies in, is delivered and dies
S.ownerPos = { restX + 5, 2 }
S.step(2)
local started = false
for i = 1, 30 do S.step(1) if self.state == "magnet" then started = true break end end
check(started and S.ghost, "inside the radius: magnetizes (ghost flight)", self.state)
local v1 = math.sqrt(S.vel[1] ^ 2 + S.vel[2] ^ 2)
S.step(8)
local v2 = math.sqrt(S.vel[1] ^ 2 + S.vel[2] ^ 2)
check(v2 > v1 + 5, "accelerates toward the owner", v1 .. " -> " .. v2)
S.step(120)
check(S.dead and #S.delivered == 1 and S.delivered[1][1] == "uid" and S.delivered[1][2] == 1 and S.flashes > 0, "delivered once, flash, gone", #S.delivered)

-- gun full (need 0): never leaves the ground although the owner stands next to it
S = newPickup({ 3, 2 }, { reOwner = 1, reWeapon = "uid", reAmount = 1, reNoPop = true })
S.need = 0
S.step(300)
check(self.state == "rest" and #S.delivered == 0, "owner does not need ammo: waits", self.state)
-- refused on arrival (e.g. filled meanwhile): drops back, keeps its rounds
S.need = 1 S.accept = 0
for i = 1, 200 do S.step(1) if #S.delivered > 0 then break end end
S.need = 0
S.step(120)
check(not S.dead and #S.delivered >= 1 and (self.state == "rest" or self.state == "pop") and not S.ghost, "refused: back on the ground", self.state)
-- partial acceptance of a stack
S = newPickup({ 3, 2 }, { reOwner = 1, reWeapon = "uid", reAmount = 3, reNoPop = true })
check(near(S.scale, 1.24), "stacks are drawn larger", S.scale)
S.accept = 1
S.step(70)
check(not S.dead and self.amount == 2 and near(S.scale, 1.12), "partial delivery keeps the rest", self.amount)
-- recall: flies in from far away even when the gun is full
S = newPickup({ 40, 2 }, { reOwner = 1, reWeapon = "uid", reAmount = 1, reNoPop = true })
S.need = 0
S.step(60)
check(S.handlers["re.pickupRecall"](nil, true, 2) == false and S.handlers["re.pickupRecall"](nil, true, 1) == true, "recall only obeys the owner")
S.step(180)
check(S.dead and #S.delivered == 1, "recalled from 40 blocks", S.pos[1])
-- cap: the 13th pickup of an owner merges into the nearest sibling; another owner's do not count
local sib = {}
for i = 1, 12 do sib[200 + i] = { owner = 1, amount = 1, state = "rest" } end
S = newPickup({ 30, 2 }, { reOwner = 1, reWeapon = "uid", reAmount = 2, reNoPop = true }, sib)
S.step(3)
check(S.dead and #S.absorbed == 1 and S.absorbed[1][1] == 201 and S.absorbed[1][2] == 2 and S.flashes == 0, "over the cap: merged into the nearest, no rounds lost", #S.absorbed)
sib[205].owner = 2
S = newPickup({ 30, 2 }, { reOwner = 1, reWeapon = "uid", reAmount = 1, reNoPop = true }, sib)
S.step(3)
check(not S.dead and #S.absorbed == 0, "11 of mine + 1 foreign: under the cap")
check(S.handlers["re.pickupAbsorb"](nil, true, 2) == 2 and self.amount == 3 and S.ttl == 20, "absorb adds rounds and restarts the lifetime")

-- ------------------------------------------------------------------ HUD: 30-round magazine
print("== hud rows")
resetRequire() re = nil reTraits = nil self = {}
local item = ASSETS[GUN .. "re_test_assaultrifle.activeitem"]
config = { getParameter = function(k, d) local v = item[k] if v == nil then return d end return v end }
local P = { reEnergy = 20, reEnergyMax = 100, reCost = 50, reAmmo = 17, reAmmoMax = 30, reDeny = 0, reBusy = true, reDraw_overclock = { seq = 1, state = "hot", duration = 4 } }
animationConfig = { animationParameter = function(k) return P[k] end }
local D, L = {}, {}
localAnimator = { clearDrawables = function() D = {} end, clearLightSources = function() L = {} end,
  addDrawable = function(d, layer) for _, c in ipairs(d.color or {}) do assert(math.type(c) == "integer", "non-integer colour") end D[#D + 1] = d end,
  addLightSource = function(l) L[#L + 1] = l end }
activeItemAnimation = { ownerPosition = function() return {100.03, 50.02} end, ownerAimPosition = function() return {110, 50} end, ownerFacingDirection = function() return 1 end, ownerArmAngle = function() return 0 end, handPosition = function(o) return o end }
world = { mainPlayer = function() return 1 end } entity = { id = function() return 1 end }
require "/items/active/reweapons/reweaponanimation.lua"
init()
for i = 1, 30 do update(1 / 60) end
local lit, dark = 0, 0
for _, d in ipairs(D) do
  if d.poly and d.color[1] == 255 and d.color[2] == 214 and d.color[3] == 110 then lit = lit + 1 end
  if d.poly and d.color[1] == 70 and d.color[2] == 62 and d.color[3] == 60 then dark = dark + 1 end
end
check(lit == 17 and dark == 13, "30-round magazine: one tick per round in two rows", lit .. "+" .. dark)
check(#L == 1, "overclock light", #L)
P.reAmmo = 0 P.reDraw_overclock = nil
for i = 1, 5 do update(1 / 60) end
check(LOG[1] == nil, "no draw errors")
print("FAILS", FAILS or 0, "LOG", #LOG)
