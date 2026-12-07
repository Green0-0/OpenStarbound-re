-- re-combat projectile spawn pipeline (DESIGN 3.5). Every projectile of a re-weapon is
-- spawned through reProjectiles.fire so traits can modify it and so it carries the
-- sourceData the target side and the energy bookkeeping need.
-- Spec fields and hook order: doc/combat/framework.md ("Projectile pipeline").

require "/scripts/vec2.lua"
require "/scripts/re/util.lua"

reProjectiles = reProjectiles or {}

local configCache = {}

-- Merged .projectile config of a type (cached; {} when unknown).
function reProjectiles.config(projectileType)
  local cfg = configCache[projectileType]
  if cfg == nil then
    local ok, result = pcall(root.projectileConfig, projectileType)
    cfg = ok and result or false
    if not ok then re.logOnce("projcfg:" .. tostring(projectileType), "unknown projectile type %s", tostring(projectileType)) end
    configCache[projectileType] = cfg
  end
  return cfg or {}
end

-- Copy of a spec that is safe to modify independently (params and behaviors are copied;
-- the attack instance and the sourceData table are shared: replace sourceData, never mutate it).
function reProjectiles.copySpec(spec)
  local out = {}
  for k, v in pairs(spec) do out[k] = v end
  if spec.params then out.params = re.copy(spec.params) end
  if spec.behaviors then out.behaviors = re.copy(spec.behaviors) end
  return out
end

local function randomInRange(v)
  if type(v) == "table" then return v[1] + math.random() * (v[2] - v[1]) end
  return v
end

-- Spawns ONE projectile from a fully resolved spec. Returns its entity id.
function reProjectiles.spawn(w, spec)
  local atk = spec.atk
  local cfg = reProjectiles.config(spec.type)
  local params = re.copy(spec.params or {})

  params.power = spec.damage or 0
  params.powerMultiplier = activeItem.ownerPowerMultiplier()

  local speedMult = spec.speedMultiplier or 1
  local speed = randomInRange(spec.speed)
  if speed == nil and speedMult ~= 1 then speed = cfg.speed or 50 end
  if speed ~= nil then params.speed = speed * speedMult end

  local lifeMult = spec.lifetimeMultiplier or 1
  local ttl = randomInRange(spec.timeToLive)
  if ttl == nil and lifeMult ~= 1 then ttl = cfg.timeToLive or 5 end
  if ttl ~= nil then params.timeToLive = ttl * lifeMult end

  -- pierce: spec.pierceCount is absolute; spec.pierce is added to the type's own count
  if spec.pierceCount ~= nil then
    params.pierceCount = spec.pierceCount
  elseif (spec.pierce or 0) ~= 0 then
    local base = cfg.pierceCount
    if base == nil then base = cfg.piercing and -1 or 0 end
    if base >= 0 then params.pierceCount = base + spec.pierce end
  end

  if (spec.bounces or 0) ~= 0 then
    local base = cfg.bounces or 0
    if base >= 0 then
      params.bounces = base + spec.bounces
      -- a projectile only bounces when its movement settings allow it (engine.md 3.1)
      params.movementSettings = re.merge({ bounceFactor = 1.0, stopOnFirstBounce = false }, params.movementSettings)
    end
  end

  local scale = spec.scale or 1
  if scale ~= 1 then params.scale = (cfg.scale or 1) * scale end
  local knockback = spec.knockback
  if knockback == nil and spec.applyStats ~= false and w:stat("knockback") ~= 1 then knockback = cfg.knockback end
  if knockback ~= nil then
    params.knockback = type(knockback) == "number" and knockback * w:stat("knockback") or knockback
  end
  if spec.statusEffects then params.statusEffects = spec.statusEffects end
  if spec.lightColor then
    params.lightColor = spec.lightColor
    -- The engine reads "lightColor" from the type config only, never from parameters, so
    -- the light is emitted by a per-tick "light" periodic action. The parameter list
    -- replaces the type's own periodicActions: keep those.
    local actions = params.periodicActions or re.copy(cfg.periodicActions or {})
    actions[#actions + 1] = { time = 0, ["repeat"] = true, action = "light", color = spec.lightColor, pointLight = true }
    params.periodicActions = actions
  end

  local extra = spec.sourceData
  if spec.noProc and not (extra and extra.noProc) then
    extra = re.copy(extra or {})
    extra.noProc = true
    spec.sourceData = extra
  end
  -- sourceData.origin of a projectile is its FIRING POINT (the "distance" target modifiers
  -- measure from there: flying weapon, delayed re-fire, halo), not the holder's position.
  -- One sourceData per (extra table, position), so a fan from one muzzle still shares it.
  local pos = spec.position
  if pos and not (extra and extra.origin) then
    local memo = atk.originExtras
    if not memo then
      memo = {}
      atk.originExtras = memo
    end
    local byPos = memo[extra or memo]
    if not byPos then
      byPos = {}
      memo[extra or memo] = byPos
    end
    local key = pos[1] .. ":" .. pos[2]
    local withOrigin = byPos[key]
    if not withOrigin then
      withOrigin = re.copy(extra or {})
      withOrigin.origin = { pos[1], pos[2] }
      byPos[key] = withOrigin
    end
    extra = withOrigin
  end
  params.damageSourceData = w:sourceData(atk, extra)

  local own = cfg.reProjectile
  local behaviors = spec.behaviors
  if (behaviors and #behaviors > 0) or spec.behaviorScripts then
    local list = {}
    re.append(list, own and own.behaviors)
    re.append(list, behaviors)
    local scripts = {}
    re.append(scripts, own and own.scripts)
    re.append(scripts, spec.behaviorScripts)
    params.reProjectile = re.merge(own or {}, { behaviors = list, scripts = scripts })
  end

  local id = world.spawnProjectile(spec.type, spec.position, w.ownerId, spec.aimVector, spec.trackSource or false, params)
  atk.projectiles = (atk.projectiles or 0) + 1
  if not spec.noHooks then w:hook("projectileSpawned", id, spec, atk) end
  return id
end

-- reProjectiles.fire(w, spec) -> list of entity ids spawned right now (delayed ones follow).
function reProjectiles.fire(w, spec)
  local atk = spec.atk or w.activeAttack
  if not atk then atk = w:newFreeAttack({ name = spec.ability or "projectile", element = spec.element }) end
  spec.atk = atk

  if not spec.position or not spec.aimVector then
    local origin = w:fireOrigin()
    spec.position = spec.position or origin.position
    spec.aimVector = spec.aimVector or { origin.aimVector[1], origin.aimVector[2] }
  end
  spec.count = spec.count or 1

  if spec.applyStats ~= false then
    spec.speedMultiplier = (spec.speedMultiplier or 1) * w:stat("projectileSpeed")
    spec.lifetimeMultiplier = (spec.lifetimeMultiplier or 1) * w:stat("projectileLifetime")
    spec.pierce = (spec.pierce or 0) + w:stat("pierce")
    spec.bounces = (spec.bounces or 0) + w:stat("bounces")
    spec.scale = (spec.scale or 1) * w:stat("size")
  end
  if not spec.noHooks then w:hook("modifyProjectile", spec, atk) end

  local specs = {}
  local count = math.max(1, math.floor(spec.count + 0.5))
  local spread = spec.spread or 0
  for i = 1, count do
    local s = count == 1 and spec or reProjectiles.copySpec(spec)
    local angle = 0
    if count > 1 and spread ~= 0 then angle = spread * ((i - 1) / (count - 1) - 0.5) end
    if spec.inaccuracy and spec.inaccuracy ~= 0 then angle = angle + sb.nrand(spec.inaccuracy, 0) end
    if angle ~= 0 then s.aimVector = vec2.rotate(spec.aimVector, angle) end
    s.count = 1
    s.index = i
    specs[i] = s
  end
  if not spec.noHooks then w:hook("expandProjectiles", specs, atk) end

  local ids = {}
  for i = 1, #specs do
    local s = specs[i]
    if (s.delay or 0) > 0 then
      w:after(s.delay, function() reProjectiles.spawn(w, s) end)
    else
      ids[#ids + 1] = reProjectiles.spawn(w, s)
    end
  end
  return ids
end
