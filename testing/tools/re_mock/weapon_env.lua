-- active item environment
function newWeaponEnv(itemPath, params)
  resetRequire()
  self = {}
  reTraits, reHits, reProjectiles, ReAbility, ReWeapon, re, reWeapon = nil, nil, nil, nil, nil, nil, nil
  local item = DEEPCOPY(ASSETS[itemPath])
  local E = { params = params or {}, config = item, sounds = {}, anim = {}, instance = {}, projectiles = {}, inflicted = {}, taken = {},
              step = 0, takenStep = 0, onGround = true, pos = {100, 50}, vel = {0, 0}, aim = {110, 50}, itemSources = {}, ownerSources = {}, effects = {}, handlers = {}, states = {}, mods = {} }
  -- run build script
  dofile("/home/user/Documents/Games/OpenStarbound-Re/OpenStarbound-re/assets/re/items/buildscripts/re_buildweapon.lua")
  E.config, E.params = build("/items/active/reweapons/ref/", item, E.params, 1, 0)
  resetRequire()
  reTraits, re = nil, nil
  config = { getParameter = function(k, d) local v = E.params[k] if v == nil then v = E.config[k] end if v == nil then return d end return DEEPCOPY(v) end }
  local hasSound = {}
  for k in pairs((E.config.animationCustom or {}).sounds or {}) do hasSound[k] = true end
  for _, k in ipairs({"electriccharge","electricfullcharge","electricchargedloop","electricactivate"}) do hasSound[k] = true end
  animator = setmetatable({
    hasSound = function(n) return hasSound[n] == true end,
    playSound = function(n) E.sounds[#E.sounds+1] = n end,
    setAnimationState = function(t, s) E.states[t] = s end,
    partPoly = function(part, prop) if E.states.swoosh and E.states.swoosh ~= "idle" then return {{0,0},{3,0},{3,2},{0,2}} end return nil end,
  }, { __index = function(t, k) return function() end end })
  activeItem = setmetatable({
    ownerEntityId = function() return 1 end,
    ownerTeam = function() return { type = "friendly", team = 1 } end,
    ownerAimPosition = function() return E.aim end,
    ownerPowerMultiplier = function() return 1 end,
    hand = function() return "primary" end,
    handPosition = function(o) return o or {0, 0} end,
    aimAngleAndDirection = function(off, pos) local dx, dy = pos[1] - E.pos[1], pos[2] - E.pos[2] local dir = dx >= 0 and 1 or -1 return math.atan(dy, math.abs(dx)), dir end,
    setInstanceValue = function(k, v) E.instance[k] = v E.params[k] = v end,
    setItemDamageSources = function(l) E.itemSources = l end,
    setDamageSources = function(l) E.ownerSources = l end,
    setScriptedAnimationParameter = function(k, v) E.anim[k] = v end,
  }, { __index = function(t, k) return function() end end })
  status = setmetatable({
    inflictedDamageSince = function(s) local out = {} for i = (s or E.step) + 1, E.step do out[#out+1] = E.inflicted[i] end return out, E.step end,
    damageTakenSince = function(s) local out = {} for i = (s or E.takenStep) + 1, E.takenStep do out[#out+1] = E.taken[i] end return out, E.takenStep end,
    setPersistentEffects = function(c, l) E.effects[c] = l end,
    clearPersistentEffects = function(c) E.effects[c] = nil end,
    stat = function() return 0 end,
  }, { __index = function(t, k) return function() end end })
  mcontroller = setmetatable({
    position = function() return E.pos end, velocity = function() return E.vel end, facingDirection = function() return E.facing or 1 end,
    onGround = function() return E.onGround end, liquidPercentage = function() return 0 end, zeroG = function() return false end,
    setVelocity = function(v) E.vel = v E.setVel = (E.setVel or 0) + 1 end,
    setYVelocity = function(v) E.yvel = v end,
    controlModifiers = function(m) E.mods = m E.modCount = (E.modCount or 0) + 1 end,
  }, { __index = function(t, k) return function() end end })
  world = setmetatable({
    spawnProjectile = function(t, pos, owner, dir, track, p) E.projectiles[#E.projectiles+1] = { type = t, pos = pos, dir = dir, params = p } return 1000 + #E.projectiles end,
    lineTileCollision = function() return false end,
    lineTileCollisionPoint = function(a, b) if a[2] ~= b[2] and a[1] == b[1] and E.ground then return { { a[1], E.ground }, { 0, 1 } } end return nil end,
    entityExists = function() return true end, entityType = function() return "monster" end,
    entityCanDamage = function() return true end, entityQuery = function() return {} end,
    distance = function(a, b) return {a[1]-b[1], a[2]-b[2]} end,
  }, { __index = function(t, k) return function() end end })
  message = { setHandler = function(n, f) E.handlers[n] = f end }
  require "/items/active/reweapons/reweapon.lua"
  init()
  E.w = self.weapon
  E.fire = "none"
  function E.tick(n) for i = 1, (n or 1) do update(1/60, E.fire, false, {}) end end
  -- report a hit of the given damage source back to the weapon
  function E.hit(ds, damage, extra)
    E.step = E.step + 1
    local n = { sourceEntityId = 1, targetEntityId = 2, position = {105, 50}, damageDealt = damage or ds.damage, healthLost = damage or ds.damage,
      hitType = "Hit", damageSourceKind = "x", targetMaterialKind = "organic", sourceData = ds.sourceData, targetType = "creature", killed = false, negated = false, boss = false }
    for k, v in pairs(extra or {}) do n[k] = v end
    E.inflicted[E.step] = n
  end
  function E.damage(amount, negated)
    E.takenStep = E.takenStep + 1
    E.taken[E.takenStep] = { sourceEntityId = 2, targetEntityId = 1, position = E.pos, damageDealt = amount, healthLost = amount, hitType = "Hit", damageSourceKind = "x", targetMaterialKind = "organic", negated = negated }
  end
  return E
end
function check(cond, name, detail)
  print((cond and "  ok   " or "  FAIL ") .. name .. (detail and ("  [" .. tostring(detail) .. "]") or ""))
  if not cond then FAILS = (FAILS or 0) + 1 end
end
function near(a, b, eps) return a ~= nil and math.abs(a - b) <= (eps or 1e-6) end
