dofile("mock.lua") dofile("weapon_env.lua")
local item = ASSETS["/items/active/reweapons/ref/re_ref_gun.activeitem"]
config = { getParameter = function(k, d) local v = item[k] if v == nil then return d end return v end }
local P = { reEnergy = 20, reEnergyMax = 80, reCost = 35, reAmmo = 5, reAmmoMax = 8, reDeny = 0, reBusy = true }
animationConfig = { animationParameter = function(k) return P[k] end }
local D = {}
localAnimator = { clearDrawables = function() D = {} end, clearLightSources = function() end, addDrawable = function(d, layer) D[#D+1] = d end, addLightSource = function() end }
activeItemAnimation = { ownerPosition = function() return {0, 0} end, ownerAimPosition = function() return {10, 0} end, ownerFacingDirection = function() return 1 end, ownerArmAngle = function() return 0 end, handPosition = function(o) return o end }
world = { mainPlayer = function() return 1 end } entity = { id = function() return 1 end }
require "/items/active/reweapons/reweaponanimation.lua"
init()
local out = io.open("frames.txt", "w")
local function dump(label)
  out:write("FRAME " .. label .. "\n")
  for _, d in ipairs(D) do
    if d.image then out:write(string.format("I %s %f %f %f\n", d.image, d.position[1], d.position[2], d.scale or 1))
    else out:write(string.format("P %f %f %f %f %d %d %d %d\n", d.position[1] + d.poly[1][1], d.position[2] + d.poly[1][2], d.position[1] + d.poly[3][1], d.position[2] + d.poly[3][2], d.color[1], d.color[2], d.color[3], d.color[4])) end
  end
end
local function run(n) for i = 1, n do update(1/60) end end
run(30) dump("idle20")
P.reCharge = { seq = 1, state = "charging", progress = 0, duration = 0.8 } run(28) dump("charging")
run(22) dump("fullflash") run(20) dump("full")
P.reCharge = { seq = 2, state = "release", progress = 1, duration = 0.8 } run(5) dump("release")
run(30)
P.reCharge = { seq = 3, state = "charging", progress = 0, duration = 0.8 } run(30)
P.reCharge = { seq = 4, state = "interrupt", progress = 0.6, duration = 0.8 } run(6) dump("interrupt")
run(40) P.reEnergy = 40 run(3) dump("gain") run(30) dump("ready")
P.reEnergy = 5 P.reDeny = 1 run(4) dump("deny")
out:close()
