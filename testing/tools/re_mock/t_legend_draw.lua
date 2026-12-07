-- offline run of the legendary trait draw handlers and the blade projectile behaviours
-- against mocks: no errors, sane drawables. Run: lua t_legend_draw.lua
dofile("mock.lua") dofile("weapon_env.lua")

local D, L
local function animEnv(itemPath, traitId, P)
  resetRequire()
  reTraits, re, reDraw, reLivingStaff = nil, nil, nil, nil
  self = {}
  local item = DEEPCOPY(ASSETS[itemPath])
  item.reWeapon.sprite = item.inventoryIcon
  local params = { reTraits = { { id = traitId, source = "bound" } } }
  config = { getParameter = function(k, d) local v = params[k] if v == nil then v = item[k] end if v == nil then return d end return v end }
  animationConfig = { animationParameter = function(k) return P[k] end }
  D, L = {}, {}
  localAnimator = { clearDrawables = function() D = {} end, clearLightSources = function() L = {} end,
    addDrawable = function(d, layer)
      assert(type(d) == "table" and type(d.image) == "string" and d.position and layer, "bad drawable")
      for _, k in ipairs(d.color or {}) do assert(k == math.floor(k) and k >= 0 and k <= 255, "bad colour component " .. tostring(k)) end
      d.layer = layer D[#D + 1] = d
    end,
    addLightSource = function(l) for _, k in ipairs(l.color) do assert(k >= 0, "bad light") end L[#L + 1] = l end }
  E = { owner = {100, 50}, aim = {110, 52}, enemies = {} }
  activeItemAnimation = { ownerPosition = function() return E.owner end, ownerAimPosition = function() return E.aim end,
    ownerFacingDirection = function() return 1 end, ownerArmAngle = function() return 0 end, handPosition = function(o) return o end }
  world = { mainPlayer = function() return 1 end, distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end,
    entityExists = function(id) return E.enemies[id] ~= nil end, entityPosition = function(id) return E.enemies[id] end,
    lineTileCollision = function() return false end }
  entity = { id = function() return 1 end }
  require "/items/active/reweapons/reweaponanimation.lua"
  init()
  check(#self.handlers == 1, traitId .. " draw handler loaded", #self.handlers)
end
local function frames(n) for i = 1, n do update(1 / 60) end end
local function count(pattern) local n = 0 for _, d in ipairs(D) do if d.image:find(pattern, 1, true) then n = n + 1 end end return n end
local function noWarn(name) check(#LOG == 0, name .. ": no script warnings", LOG[1]) LOG = {} end

print("== blades draw")
local P = { reDraw_legend_orbiting_blades = { seq = 1, slots = {1, 1, 0, 0, 0}, phase = 1.0, launchSeq = 0 } }
animEnv("/items/active/reweapons/ref/re_ref_sword.activeitem", "legend_orbiting_blades", P)
frames(5)
check(count("ironbroadsword.png") == 2 and count("glow.png") == 2, "two blades forming", count("ironbroadsword.png"))
frames(60)
check(count("ironbroadsword.png") == 2 and count("glow.png") == 0 and #L == 1, "two blades formed, light on")
local layers = {} for _, d in ipairs(D) do layers[d.layer] = true end
P.reDraw_legend_orbiting_blades = { seq = 2, slots = {1, 1, 1, 1, 1}, phase = self.handlers[1].angle % (2 * math.pi), launchSeq = 0 }
frames(90)
check(count("ironbroadsword.png") == 5, "five blades")
layers = {} for _, d in ipairs(D) do layers[d.layer] = true end
check(layers["Player-1"] and layers["Player+1"], "depth sorted around the holder")
P.reDraw_legend_orbiting_blades = { seq = 3, slots = {1, 0, 1, 1, 1}, phase = self.handlers[1].angle % (2 * math.pi), launchSeq = 1, launchSlot = 2 }
frames(2)
check(count("ironbroadsword.png") == 4 and count("ring.png") == 1, "launched blade gone, burst ring", count("ring.png"))
frames(30)
check(count("ring.png") == 0, "burst over")
P.reDraw_legend_orbiting_blades = nil
frames(2)
check(count("ironbroadsword.png") == 0, "nothing without data")
noWarn("blades")

print("== halo draw")
P = { reDraw_legend_gun_halo = { seq = 1, phase = 0.5, n = 5, muzzle = 1.5, shotSeq = 0, shot = {} } }
animEnv("/items/active/reweapons/ref/re_ref_gun.activeitem", "legend_gun_halo", P)
frames(10)
check(count("ironrevolver.png") == 5 and count("ring.png") == 1, "five copies and the halo ring", count("ironrevolver.png"))
local above = true for _, d in ipairs(D) do if d.position[2] < 52.5 then above = false end end
check(above, "everything above the head")
P.reDraw_legend_gun_halo = { seq = 2, phase = self.handlers[1].angle % (2 * math.pi), n = 5, muzzle = 1.5, shotSeq = 1, shot = {1, 1, 1, 1, 1} }
frames(1)
check(count("muzzleflash.png") == 5 and #L == 6, "five muzzle flashes with lights", count("muzzleflash.png"))
frames(10)
check(count("muzzleflash.png") == 0, "flashes over")
E.aim = {90, 52}
frames(2)
local mirrored = 0 for _, d in ipairs(D) do if d.mirrored then mirrored = mirrored + 1 end end
check(mirrored == 5, "copies flip when aiming left", mirrored)
P.reDraw_legend_gun_halo = { seq = 3, phase = 0, n = 5, muzzle = 1.5, shotSeq = 2, shot = {0, 0, 1, 0, 0}, aim = {120, 60} }
frames(1)
check(count("muzzleflash.png") == 1, "secondary: one copy flashes", count("muzzleflash.png"))
noWarn("halo")

print("== living staff draw")
P = { reDraw_legend_living_staff = { seq = 1, mode = "idle", pos = {98.3, 52.3}, vel = {0, 0}, rot = 0, tip = 2.6, element = "electric", cseq = 0, focusSeq = 0, snapSeq = 0 } }
animEnv("/items/active/reweapons/ref/re_ref_staff.activeitem", "legend_living_staff", P)
frames(30)
check(count("teslastaff.png") == 1 and count("glow.png") == 1 and #L == 1, "idle: staff with aura", count("teslastaff.png"))
local h = self.handlers[1]
check(math.abs(h.s.pos[1] - 98.3) < 0.2 and math.abs(h.s.pos[2] - 52.3) < 0.2, "idle hover point matches the weapon side", h.s.pos[1])
E.enemies[9] = {114, 50}
P.reDraw_legend_living_staff = { seq = 2, mode = "seek", target = 9, pos = {98.3, 52.3}, vel = {0, 0}, rot = 0, tip = 2.6, element = "electric", cseq = 0, focusSeq = 0, snapSeq = 0 }
frames(12)
check(count("teslastaff.png") >= 2, "travelling: motion trail", count("teslastaff.png"))
frames(60)
local dx, dy = 114 - h.s.pos[1], 50 - h.s.pos[2]
check(math.abs(math.sqrt(dx * dx + dy * dy) - 8) < 0.3, "holds at casting range", math.sqrt(dx * dx + dy * dy))
P.reDraw_legend_living_staff = { seq = 3, mode = "charge", target = 9, pos = { h.s.pos[1], h.s.pos[2] }, vel = {0, 0}, rot = 0, tip = 2.6, element = "electric", cseq = 1, cd = 1.0, cp = 0, focusSeq = 0, snapSeq = 0 }
frames(30)
check(count("glow.png") == 3 and (count("spark.png") + count("mote.png")) >= 4, "charging: orb and motes", count("glow.png"))
frames(35)
check(h.fullT ~= nil and count("ring.png") == 1, "full: ring pop")
-- the staff points at the target
local want = math.atan(50 - h.s.pos[2], 114 - h.s.pos[1]) - math.pi / 2
check(math.abs(((h.s.rot - want + math.pi) % (2 * math.pi)) - math.pi) < 0.05, "points at the target", h.s.rot)
P.reDraw_legend_living_staff = { seq = 4, mode = "cast", target = 9, pos = { h.s.pos[1], h.s.pos[2] }, vel = {0, 0}, rot = h.s.rot, tip = 2.6, element = "electric", cseq = 1, focusSeq = 1, focus = 9, snapSeq = 0 }
frames(2)
check(count("ring.png") == 2, "cast ring + focus ping", count("ring.png"))
P.reDraw_legend_living_staff = { seq = 5, mode = "held", pos = {100.6, 50.2}, vel = {0, 0}, rot = 0, tip = 2.6, element = "electric", cseq = 1, focusSeq = 1, snapSeq = 0 }
frames(3)
check(count("teslastaff.png") == 1, "recall afterimage")
frames(20)
check(#D - count("/hud/") == 0, "held: the handler draws nothing", #D - count("/hud/"))
P.reDraw_legend_living_staff = { seq = 6, mode = "idle", pos = {100.6, 50.2}, vel = {-5, 9}, rot = 0, tip = 2.6, element = "electric", cseq = 1, focusSeq = 1, snapSeq = 1 }
frames(3)
check(count("teslastaff.png") == 1 and math.abs(h.s.pos[1] - 100.6) < 1, "released from the hand", h.s.pos[1])
noWarn("staff")

-- ---------------------------------------------------------------- projectile behaviours
print("== blade projectile")
resetRequire() re = nil self = {}
local V = { vel = {70, 0}, pos = {100, 52}, rot = 0, died = false, spawned = {} }
local cfg = ASSETS["/projectiles/re/traits/legend_blade/re_legendblade.projectile"]
local pp = { processing = "?x", reBlade = { target = {110, 50}, targetId = 7, trackRadius = 6, spin = 26, angle = 0, swing = { time = 0.3, turns = 1, knockback = 14, damageKind = "broadsword" } } }
config = { getParameter = function(k, d) local v = pp[k] if v == nil then v = cfg[k] end if v == nil then return d end return v end }
projectile = { sourceEntity = function() return 1 end, die = function() V.died = true end, power = function() return 2.875 end,
  powerMultiplier = function() return 1 end, sourceData = function() return { re = true, kind = "trait" } end, scale = function() return 1 end }
mcontroller = { velocity = function() return V.vel end, position = function() return V.pos end, setVelocity = function(v) V.vel = v end,
  setRotation = function(r) V.rot = r end, setPosition = function(p) V.pos = p end }
world = { distance = function(a, b) return { a[1] - b[1], a[2] - b[2] } end, entityExists = function() return true end,
  entityPosition = function() return {111, 50} end, lineTileCollision = function() return false end,
  spawnProjectile = function(t, pos, owner, dir, track, p) V.spawned[#V.spawned + 1] = { type = t, pos = pos, params = p } return 5 end }
entity = { id = function() return 99 end }
require "/projectiles/re/reprojectile.lua"
init()
local ticks = 0
while not V.died and ticks < 200 do
  update(1 / 60)
  V.pos = { V.pos[1] + V.vel[1] / 60, V.pos[2] + V.vel[2] / 60 }
  ticks = ticks + 1
end
check(V.died and #V.spawned == 1, "arrives and spawns the swing", ticks)
local sw = V.spawned[1]
check(sw.type == "re_legendbladeswing" and near(sw.pos[1], 111) and sw.params.power == 2.875 and sw.params.damageSourceData.kind == "trait"
  and sw.params.processing == "?x" and sw.params.damageKind == "broadsword", "swing inherits damage, sourceData, sprite; follows the enemy", sw.pos[1])
check(V.rot > 1, "spins in flight", V.rot)
-- swing
resetRequire() re = nil self = {} reBehaviors = nil
cfg = ASSETS["/projectiles/re/traits/legend_blade/re_legendbladeswing.projectile"]
pp = sw.params
require "/projectiles/re/reprojectile.lua"
init()
local r0 = V.rot
for i = 1, 18 do update(1 / 60) end
check(near(V.rot - pp.reBlade.angle, 2 * math.pi, 0.01), "one full turn", V.rot - pp.reBlade.angle)
check(#LOG == 0, "no script warnings", LOG[1])
print(FAILS and (FAILS .. " FAILED") or "all ok")
