dofile("mock.lua") dofile("weapon_env.lua")
local E = newWeaponEnv("/items/active/reweapons/ref/re_ref_sword.activeitem", { reTraits = { { id = "re_ref_wisp", source = "random" } } })
local w = E.w
reTraits.scripts.re_ref_wisp.hitDealt = function() error("boom") end
reTraits.scripts.re_ref_wisp.update = function() error("tick boom") end
E.fire = "primary" E.tick(2) E.fire = "none"
local ds for i = 1, 30 do E.tick(1) if #E.itemSources > 0 then ds = E.itemSources[1] break end end
E.hit(ds) E.tick(1) E.hit(ds) E.tick(60)
check(near(w.energy, 2.5) and #LOG == 2, "erroring hooks logged once each, weapon lives", #LOG)
ReAbility.types.combo.run = function(self, atk) self:wait(0.05) error("run boom") end
E.fire = "primary" E.tick(2) E.fire = "none" E.tick(30)
check(w.state == "idle" and #LOG == 3, "erroring run aborts to idle", w.state)
E.fire = "primary" E.tick(2) E.fire = "none" E.tick(30)
check(#LOG == 3, "same error not logged twice")
-- counter-style negation plumbing
w:setDamageNegation(true) check(E.effects.reWeaponNegate ~= nil, "negation on")
local neg = 0
w.dispatcher:add({ damageNegated = function(self, w, n) neg = neg + 1 end }, "probe")
E.damage(0, true) E.tick(1)
check(neg == 1, "damageNegated hook")
uninit() check(E.effects.reWeaponNegate == nil, "negation cleared on uninit")
print("FAILS", FAILS or 0)

-- pickup script
resetRequire() re = nil self = {}
local V = { pos = {10, 0}, vel = {0, 0}, died = false, params = nil, sent = 0, answer = 1 }
config = { getParameter = function(k, d) return ({ reOwner = 1, reWeapon = "W", reAmount = 2 })[k] or d end }
projectile = { sourceEntity = function() return 1 end, die = function() V.died = true end }
mcontroller = { position = function() return V.pos end, approachVelocity = function(v) V.vel = v end, applyParameters = function(p) V.params = p end }
world = { entityExists = function() return true end, entityPosition = function() return {0, 0} end, distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end,
  sendEntityMessage = function(id, msg, uid, amount) V.sent = V.sent + 1 V.msg = { id, msg, uid, amount } return { finished = function() return true end, succeeded = function() return true end, result = function() return V.answer end } end }
require "/projectiles/re/reammopickup.lua"
init()
for i = 1, 30 do update(1/60) end
check(V.params == nil, "outside magnet radius: idle")
V.pos = {5, 0} for i = 1, 5 do update(1/60) end
check(V.params and V.params.gravityEnabled == false and V.vel[1] < 0, "magnetized toward owner")
V.pos = {1, 0} V.answer = 0 update(1/60) update(1/60)
check(V.sent == 1 and V.msg[2] == "re.ammoPickup" and V.msg[3] == "W" and V.msg[4] == 2 and not V.died, "refused pickup stays")
check(V.params.gravityEnabled == true, "refused pickup drops")
V.answer = 2 for i = 1, 70 do update(1/60) end
check(V.died, "accepted pickup dies")
print("FAILS", FAILS or 0)
