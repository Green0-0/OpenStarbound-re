dofile("mock.lua") dofile("weapon_env.lua")
local item = ASSETS["/items/active/reweapons/ref/re_ref_gun.activeitem"]
local params = { reTraits = { { id = "re_ref_wisp", source = "random" } } }
config = { getParameter = function(k, d) local v = params[k] if v == nil then v = item[k] end if v == nil then return d end return v end }
local P = { reEnergy = 20, reEnergyMax = 80, reCost = 35, reAmmo = 5, reAmmoMax = 8, reDeny = 0, reBusy = false, reDraw_re_ref_wisp = { count = 2, of = 4, strikes = 0 } }
animationConfig = { animationParameter = function(k) return P[k] end }
local D, L = {}, {}
localAnimator = { clearDrawables = function() D = {} end, clearLightSources = function() L = {} end,
  addDrawable = function(d, layer) assert(type(d) == "table") if d.image then assert(type(d.image) == "string") assert(d.position) end d.layer = layer D[#D+1] = d end,
  addLightSource = function(l) L[#L+1] = l end }
activeItemAnimation = { ownerPosition = function() return {100.03, 50.02} end, ownerAimPosition = function() return {110, 50} end, ownerFacingDirection = function() return 1 end, ownerArmAngle = function() return 0 end, handPosition = function(o) return o end }
world = { mainPlayer = function() return 1 end }
entity = { id = function() return 1 end }
require "/items/active/reweapons/reweaponanimation.lua"
init()
for i = 1, 30 do update(1/60) end
local imgs = {} for _, d in ipairs(D) do if d.image then imgs[#imgs+1] = d.image:match("([^/]+)$") end end
print(#D, #L, table.concat(imgs, " "))
check(#L == 1, "wisp light")
check(#D >= 13, "gauges drawn", #D)
P.reCharge = { seq = 1, state = "charging", progress = 0.1, duration = 0.8 }
for i = 1, 20 do update(1/60) end
check(self.charge and near(self.charge.progress, 0.1 + 20/60/0.8, 0.02), "charge progress interpolated", self.charge and self.charge.progress)
for i = 1, 40 do update(1/60) end
check(self.charge.progress == 1 and self.charge.fullT > 0, "full")
P.reCharge = { seq = 2, state = "interrupt", progress = 1, duration = 0.8 }
update(1/60) check(self.charge.mode == "interrupt", "interrupt mode")
for i = 1, 40 do update(1/60) end
check(self.charge == nil, "bar gone")
P.reEnergy = 80 P.reAmmo = 8 P.reDeny = 1
for i = 1, 400 do update(1/60) end
local n = 0 for _, d in ipairs(D) do if d.layer == "Overlay" then n = n + 1 end end
check(n == 0 and self.gaugeAlpha == 0, "gauges hidden when idle and full", n)
print("FAILS", FAILS or 0, "LOG", #LOG)

-- projectile behaviours
print("== reprojectile")
resetRequire() re = nil self = {}
local V = { vel = {40, 0}, pos = {0, 0}, died = false }
config = { getParameter = function(k, d) if k == "reProjectile" then return { behaviors = { { type = "homing", target = "aim", turnRate = 6 }, { type = "decelerate", delay = 0.2, time = 0.3 }, { type = "bogus" } } } end return d end }
projectile = { sourceEntity = function() return 1 end, die = function() V.died = true end, pierceCount = function() return 0 end, timeToLive = function() return 1 end }
mcontroller = { velocity = function() return V.vel end, position = function() return V.pos end, setVelocity = function(v) V.vel = v end }
world = { entityExists = function() return true end, entityAimPosition = function() return {0, 30} end, distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end }
require "/projectiles/re/reprojectile.lua"
init()
for i = 1, 6 do update(1/60) V.pos = { V.pos[1] + V.vel[1]/60, V.pos[2] + V.vel[2]/60 } end
check(V.vel[2] > 15 and near(math.sqrt(V.vel[1]^2 + V.vel[2]^2), 40, 1e-6), "homing turns toward aim, keeps speed", V.vel[2])
for i = 1, 40 do update(1/60) end
check(V.died, "decelerate -> die")
hit(5, {}) bounce() destroy()
print("FAILS", FAILS or 0)
