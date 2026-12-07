-- offline checks of the three legendary traits (legend_orbiting_blades, legend_gun_halo,
-- legend_living_staff) against the mocked engine API. Run: lua t_legend.lua
dofile("mock.lua") dofile("weapon_env.lua")

root.imageSize = function(p) if p:find("staff") then return {23, 64} elseif p:find("revolver") then return {20, 10} end return {15, 45} end
root.nonEmptyRegion = function(p) return {6, 14, 17, 56} end

-- world with entities and one optional vertical wall
local function installWorld(E)
  E.enemies = {}            -- id -> {x, y}
  E.wallX = nil
  E.held = true
  local function crosses(a, b) return E.wallX ~= nil and ((a[1] - E.wallX) * (b[1] - E.wallX) < 0) end
  world.entityQuery = function(pos, radius)
    local out = {}
    for id, p in pairs(E.enemies) do
      local dx, dy = p[1] - pos[1], p[2] - pos[2]
      if dx * dx + dy * dy <= radius * radius then out[#out + 1] = { id = id, d = dx * dx + dy * dy } end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    for i = 1, #out do out[i] = out[i].id end
    return out
  end
  world.entityPosition = function(id) return E.enemies[id] end
  world.entityExists = function(id) return E.enemies[id] ~= nil end
  world.lineTileCollision = function(a, b) return crosses(a, b) end
  world.lineTileCollisionPoint = function(a, b)
    if not crosses(a, b) then return nil end
    local t = (E.wallX - a[1]) / (b[1] - a[1])
    return { { E.wallX, a[2] + (b[2] - a[2]) * t }, { 0, 0 } }
  end
  mcontroller.facingDirection = function() return 1 end
  activeItem.setHoldingItem = function(h) E.held = h end
  activeItem.setFacingDirection = function(d) E.facingSet = d end
end

local function draw(E, id) return E.anim["reDraw_" .. id] end
local function filled(d) local n = 0 for _, v in ipairs(d.slots) do n = n + v end return n end

-- ============================================================== blades
print("== legend_orbiting_blades")
do
  local E = newWeaponEnv("/items/active/reweapons/ref/re_ref_sword.activeitem", { reTraits = { { id = "legend_orbiting_blades", source = "bound" } } })
  installWorld(E)
  local w = E.w
  check(w:hasTrait("legend_orbiting_blades"), "trait accepted on melee")
  check(filled(draw(E, "legend_orbiting_blades")) == 0, "starts empty")
  E.tick(151)
  check(filled(draw(E, "legend_orbiting_blades")) == 1, "first blade after 2.5 s", filled(draw(E, "legend_orbiting_blades")))
  E.tick(60 * 13)
  check(filled(draw(E, "legend_orbiting_blades")) == 5, "caps at 5", filled(draw(E, "legend_orbiting_blades")))

  -- miss with nothing near the cursor: no launch
  E.aim = {120, 50}
  E.fire = "primary" E.tick(3) E.fire = "none" E.tick(60)
  check(#E.projectiles == 0, "miss without an enemy near the cursor launches nothing", #E.projectiles)

  -- miss with an enemy near the cursor: one blade, 50% of the swing
  E.enemies[7] = {121, 50}
  E.tick(40)
  local n0 = #E.projectiles
  E.fire = "primary" E.tick(3) E.fire = "none"
  local launchTick
  for i = 1, 60 do E.tick(1) if #E.projectiles > n0 and not launchTick then launchTick = i end end
  check(#E.projectiles == n0 + 1, "missed swing launches exactly one blade", #E.projectiles - n0)
  print("   launched " .. tostring(launchTick) .. " ticks after the release")
  local p = E.projectiles[#E.projectiles]
  check(p.type == "re_legendblade", "blade projectile type", p.type)
  local swing = w.attacks and w.lastAttack
  check(near(p.params.power, 11.5 * 0.5 * 0.5, 1e-4) or near(p.params.power, 11.5 * 0.4 * 0.5, 1e-4), "50% of the missed swing", p.params.power)
  local sd = p.params.damageSourceData
  check(sd.kind == "trait" and sd.tag == "orbitblade" and not sd.noProc, "sourceData kind trait, procs allowed", sd.kind)
  check(p.params.reBlade.targetId == 7 and p.params.reBlade.target[1] == 121, "flies to the enemy near the cursor")
  check(p.params.processing:find("blendmult=/items/active/weapons/protectorate/ironbroadsword.png", 1, true) ~= nil, "weapon sprite on the projectile", p.params.processing)
  check(filled(draw(E, "legend_orbiting_blades")) == 4, "one blade spent", filled(draw(E, "legend_orbiting_blades")))
  -- energy: the blade's hit grants half the swing's budget
  local e0 = w.energy
  E.hit({ sourceData = sd, damage = 2.875 }) E.tick(1)
  check(near(w.energy - e0, 0.5 * 5 * 0.5, 1e-4) or near(w.energy - e0, 0.5 * 5 * 0.4, 1e-4), "blade hit grants half the swing's energy", w.energy - e0)

  -- a swing that hits launches nothing
  E.tick(60)
  n0 = #E.projectiles
  E.fire = "primary" E.tick(3) E.fire = "none"
  local hitDone = false
  for i = 1, 70 do
    E.tick(1)
    if not hitDone and #E.itemSources > 0 then E.hit(E.itemSources[1]) hitDone = true end
  end
  check(hitDone, "swing had a hitbox")
  check(#E.projectiles == n0, "a swing that hits launches nothing", #E.projectiles - n0)

  -- respawn after spending
  check(filled(draw(E, "legend_orbiting_blades")) == 5, "the spent blade formed again", filled(draw(E, "legend_orbiting_blades")))
  uninit()
  check(E.instance.reLegendBlades ~= nil and draw(E, "legend_orbiting_blades") == nil, "count stored, draw data cleared", E.instance.reLegendBlades)
end

-- ============================================================== halo
print("== legend_gun_halo")
do
  local E = newWeaponEnv("/items/active/reweapons/ref/re_ref_gun.activeitem", { reEnergy = 300, reTraits = { { id = "legend_gun_halo", source = "bound" } } })
  installWorld(E)
  local w = E.w
  check(near(w.energyMax, 400), "energy limit x5", w.energyMax)
  check(near(w.energy, 300), "stored energy above the base limit survives", w.energy)
  check(w.held == false, "weapon not held")
  check(E.config.tooltipFields ~= nil, "tooltip built")
  E.aim = {115, 52}
  E.tick(5)
  E.fire = "primary" E.tick(1) E.fire = "none" E.tick(2)
  check(#E.projectiles == 5, "five projectiles per trigger pull", #E.projectiles)
  check(near(w.ammo, 7), "one ammo per pull", w.ammo)
  local ok, distinct = true, {}
  for i = 1, 5 do
    local p = E.projectiles[i]
    if not near(p.params.power, 9 * 0.4 * 0.25, 1e-4) then ok = false end
    if p.pos[2] < 52 then ok = false end
    distinct[string.format("%.2f,%.2f", p.pos[1], p.pos[2])] = true
    -- each aims at the cursor from where it is
    local dx, dy = 115 - p.pos[1], 52 - p.pos[2]
    local m = math.sqrt(dx * dx + dy * dy)
    if math.abs(p.dir[1] - dx / m) > 0.03 or math.abs(p.dir[2] - dy / m) > 0.03 then ok = false end
  end
  local nd = 0 for _ in pairs(distinct) do nd = nd + 1 end
  check(ok, "each copy: 25% damage, above the head, aimed at the cursor", E.projectiles[1].params.power)
  check(nd == 5, "five different muzzles", nd)
  local d = draw(E, "legend_gun_halo")
  check(d and d.shotSeq == 1 and d.shot[1] == 1 and d.shot[5] == 1, "shot published for the draw handler")
  -- energy: a fifth of the pull's budget per hit, five hits = the full budget
  local e0 = w.energy
  E.hit({ sourceData = E.projectiles[1].params.damageSourceData, damage = 0.9 }) E.tick(1)
  check(near(w.energy - e0, 5 * 0.4 / 5, 1e-4), "one hit pays a fifth", w.energy - e0)
  local drops0 = #E.projectiles
  for i = 2, 5 do E.hit({ sourceData = E.projectiles[i].params.damageSourceData, damage = 0.9 }) end
  E.tick(1)
  check(near(w.energy - e0, 5 * 0.4, 1e-4), "five hits pay the full budget", w.energy - e0)
  local pickups = 0
  for i = drops0, #E.projectiles do if E.projectiles[i].type == "re_ammopickup" then pickups = pickups + 1 end end
  check(pickups <= 1, "at most one ammo pickup per pull", pickups)

  -- secondary: one copy, full damage
  E.tick(40)
  local n0 = #E.projectiles
  local eBefore = w.energy
  E.fire = "alt" E.tick(2) E.fire = "none" E.tick(40)
  local shots, same, first = 0, true, nil
  for i = n0 + 1, #E.projectiles do
    local p = E.projectiles[i]
    if p.type == "re_refbullet" then
      shots = shots + 1
      if not near(p.params.power, 7, 1e-4) then same = false end
    end
  end
  check(shots == 3, "overdrive fires its 3 shots once (not x5)", shots)
  check(same, "secondary at full damage")
  check(near(eBefore - w.energy, 35), "secondary cost unchanged", eBefore - w.energy)
  check(w.lastAttack.data.haloCopy ~= nil, "one random copy per use", w.lastAttack.data.haloCopy)

  -- low ceiling / wall: nothing is fired from behind terrain
  E.wallX = 100.9
  E.aim = {90, 50}
  E.tick(30)
  n0 = #E.projectiles
  E.fire = "primary" E.tick(1) E.fire = "none" E.tick(2)
  local behind = 0
  for i = n0 + 1, #E.projectiles do if E.projectiles[i].pos[1] > 100.9 then behind = behind + 1 end end
  check(#E.projectiles - n0 == 5 and behind == 0, "copies behind a wall fire from the free side", behind)
  uninit()
  check(E.held == true, "held again after uninit")
end

-- ============================================================== living staff
print("== legend_living_staff")
do
  local E = newWeaponEnv("/items/active/reweapons/ref/re_ref_staff.activeitem", { reEnergy = 100, reTraits = { { id = "legend_living_staff", source = "bound" } } })
  installWorld(E)
  local w = E.w
  local t = w:trait("legend_living_staff")
  check(w.held == false and w.detached == true, "staff leaves the hand")
  E.tick(60)
  check(#E.projectiles == 0 and w.state == "idle", "no enemy: idle")
  local hover = t.s.pos
  check(math.abs(hover[1] - (100 - 1.7)) < 0.3 and math.abs(hover[2] - 52.3) < 0.3, "hovers behind the holder", hover[1] .. "," .. hover[2])
  check(E.facingSet == 0, "holder's facing is free")

  -- an enemy 14 blocks away: flies there, charges, casts, with no input at all
  E.enemies[9] = {114, 50}
  local sawCharge, castTick, maxSpeed, lastPos = false, nil, 0, { t.s.pos[1], t.s.pos[2] }
  for i = 1, 240 do
    E.tick(1)
    if w.state == "charging" then sawCharge = true end
    if #E.projectiles > 0 and not castTick then castTick = i end
    local dx, dy = t.s.pos[1] - lastPos[1], t.s.pos[2] - lastPos[2]
    maxSpeed = math.max(maxSpeed, math.sqrt(dx * dx + dy * dy) * 60)
    lastPos = { t.s.pos[1], t.s.pos[2] }
    if i == 60 then E.damage(5) end
  end
  check(sawCharge and castTick ~= nil, "charges and casts by itself", castTick)
  print("   first cast after " .. tostring(castTick) .. " ticks, top speed " .. string.format("%.1f", maxSpeed))
  check(maxSpeed <= 30.5, "speed capped", maxSpeed)
  local p = E.projectiles[1]
  local dx, dy = 114 - p.pos[1], 50 - p.pos[2]
  local dist = math.sqrt(dx * dx + dy * dy)
  check(dist <= 8 * 1.2 + 0.1 and dist >= 3, "fired from the staff at casting range", dist)
  check(math.abs(p.pos[1] - 100) > 3, "origin is the staff, not the holder", p.pos[1])
  check(near(p.params.power, 10 * 1.4 * 1.2 / 3, 1e-4), "normal charged damage", p.params.power)
  check(p.params.damageSourceData.kind == "charged", "it is the weapon's charged attack")
  check((E.modCount or 0) == 0 and (E.setVel or 0) == 0, "holder never locked or frozen", tostring(E.modCount) .. "/" .. tostring(E.setVel))
  check(E.effects.reWeaponLock == nil, "no tech lock")
  -- middle bolt aims at the enemy
  local mid = E.projectiles[2]
  local mdx, mdy = 114 - mid.pos[1], 50 - mid.pos[2]
  local mm = math.sqrt(mdx * mdx + mdy * mdy)
  check(math.abs(mid.dir[1] - mdx / mm) < 0.02 and math.abs(mid.dir[2] - mdy / mm) < 0.02, "aims at the target", mid.dir[1] .. "," .. mid.dir[2])
  local d = draw(E, "legend_living_staff")
  check(d and d.target == 9 and d.pos ~= nil, "draw data published", d and d.mode)

  -- left click does not fire, it focuses
  E.enemies[10] = {95, 50}
  E.aim = {95, 50}
  E.fire = "primary" E.tick(2) E.fire = "none" E.tick(2)
  check(t.focusId == 10 and t.targetId == 10, "left click focuses the enemy near the cursor", t.targetId)
  E.enemies[10] = nil
  E.tick(30)

  -- right click: back to the hand, secondary from the holder, then off again
  local n0 = #E.projectiles
  E.aim = {110, 50}
  local heldDuring, e0 = false, w.energy
  -- a press during the staff's own cast sequence is queued by the core until it ends
  E.fire = "alt" E.tick(2) E.fire = "none"
  for i = 1, 40 do
    E.tick(1)
    if w.state == "secondary" and E.held == true and w.detached == false then heldDuring = true end
  end
  local nova = 0
  for i = n0 + 1, #E.projectiles do
    local q = E.projectiles[i]
    if near(q.params.power, 5, 1e-4) and near(q.pos[1], 100) and near(q.pos[2], 50) then nova = nova + 1 end
  end
  check(heldDuring, "staff is in the hand while the secondary runs")
  check(nova == 10, "secondary fired once, from the holder", nova)
  check(near(e0 - w.energy, 40), "secondary cost", e0 - w.energy)
  E.tick(60)
  check(E.held == false and w.detached == true and t.mode ~= "held", "flies off again", t.mode)

  -- a wall between everything and the enemy: nothing fires
  E.enemies[9] = nil
  E.tick(120)
  E.wallX = 106
  E.enemies[11] = {112, 50}
  n0 = #E.projectiles
  E.tick(300)
  check(#E.projectiles == n0, "nothing fires through a wall", #E.projectiles - n0)
  check(t.s.pos[1] < 106, "staff did not pass the wall", t.s.pos[1])
  uninit()
  check(E.held == true and w.detached == false, "restored on uninit")
end

print(FAILS and (FAILS .. " FAILED") or "all ok")
