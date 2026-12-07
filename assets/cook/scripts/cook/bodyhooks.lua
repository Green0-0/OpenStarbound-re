-- cook: BODY side of the food buffs (doc/cooking-overhaul/DESIGN.md 8.2; runtime.md "Body hooks").
--
-- Loaded into EVERY status controller through /re/statushooks.config primaryScriptSources
-- (patched in after /scripts/cook/queue.lua). It only does work for players; for everything else
-- the wrapped init / update / applyDamageRequest are plain pass-throughs.
--
-- Being the last primary script, its applyDamageRequest wraps everything else (player_primary,
-- FU's wrappers, the re damage pipeline), so it sees EVERY request aimed at the player: re-weapon
-- hits, vanilla / FU monster hits and projectiles, status-effect self damage (DoTs, hazards),
-- fall damage. It reads the status property cookTotals written by the queue (R1) and implements
-- the ids whose buffs.config apply is not a plain stat (kind "hook" / "effect", or missing):
--
--   defense   def_lowhp def_fullhp def_still def_moving def_airborne def_liquid def_projectile
--             def_contact def_boss (summed with core_defense: damage x (1+core)/(1+core+cond)),
--             def_dot def_hazard_dmg (x (1 - v)), def_dodge, def_flat, def_hitcap, def_iframes,
--             def_statusdur, def_stagger (stat fallback)
--   shields   shd_barrier, shd_overheal, shd_thorns, shd_block / shd_perfect (stat fallbacks)
--   sustain   sus_regen sus_regen_ooc sus_regen_still sus_regen_lowhp sus_photosynth sus_tidal,
--             sus_secondwind, sus_cleanse, sus_medkit, sus_healbonus (stat fallback)
--   energy    en_onhurt en_still en_calm, en_tech_* (stat fallbacks); en_techcost lives in
--             /scripts/cook/techcost.lua (tech contexts)
--   mobility  mob_speed mob_jump mob_air mob_lowgrav mob_swim mob_posthurt mob_feather
--             mob_doublejump mob_wallcling mob_waterwalk mob_lavawalk, mob_slowimm_* / mob_noslip
--             (stat fallbacks)
--   env       env_storm (ownerless weather projectiles), env_glow, stat fallbacks for breath,
--             weather, hunger, madness; the hazard kinds live in /scripts/cook/hazardscale.lua
--   utility   uti_pickup uti_pets uti_sense (uti_pixels / uti_mining: playerbody.lua), stat fallbacks charisma research appetite
--
-- Messages (player master): cook.heal (fraction of max health; overflow feeds shd_overheal),
-- cook.bodyInfo () -> debug snapshot.

require "/scripts/cook/bodyshared.lua"

cookBody = cookBody or {}
local B = cookBody
local CS = cookBodyShared
local num, clamp = CS.num, CS.clamp

B.CATEGORY = "cookBody"

-- Ids handled here (weapon-side ids belong to /scripts/cook/foodweapon.lua).
B.IDS = {
  "def_lowhp", "def_fullhp", "def_still", "def_moving", "def_airborne", "def_liquid", "def_projectile",
  "def_contact", "def_boss", "def_dot", "def_hazard_dmg", "def_dodge", "def_flat", "def_hitcap",
  "def_iframes", "def_stagger", "def_statusdur",
  "shd_barrier", "shd_block", "shd_perfect", "shd_overheal", "shd_thorns",
  "sus_regen", "sus_regen_ooc", "sus_regen_still", "sus_regen_lowhp", "sus_healbonus", "sus_secondwind",
  "sus_cleanse", "sus_medkit", "sus_photosynth", "sus_tidal",
  "en_onhurt", "en_still", "en_calm",
  "en_tech_dash", "en_tech_jump", "en_tech_heal", "en_tech_defense", "en_tech_phase", "en_tech_bomb",
  "mob_speed", "mob_jump", "mob_air", "mob_lowgrav", "mob_swim", "mob_posthurt", "mob_feather",
  "mob_doublejump", "mob_wallcling", "mob_waterwalk", "mob_lavawalk",
  "mob_slowimm_mud", "mob_slowimm_snow", "mob_slowimm_slime", "mob_slowimm_tar", "mob_slowimm_sand", "mob_noslip",
  "env_storm", "env_madness", "env_breathmax", "env_breathregen", "env_breathdrain", "env_weather", "env_hunger",
  "env_glow",
  "uti_pickup", "uti_charisma", "uti_research", "uti_appetite", "uti_pets", "uti_sense"
}

-- Ids whose damage-time logic needs the wrapper to look at a request.
B.DAMAGE_IDS = {
  "def_lowhp", "def_fullhp", "def_still", "def_moving", "def_airborne", "def_liquid", "def_projectile",
  "def_contact", "def_boss", "def_dot", "def_hazard_dmg", "def_dodge", "def_flat", "def_hitcap", "def_iframes",
  "def_statusdur", "shd_thorns", "sus_secondwind", "en_onhurt", "mob_posthurt", "env_storm"
}

local DEFAULTS = {
  totalsInterval = 0.25, lowHealth = 0.3, fullHealth = 0.999, stillDelay = 0.5, stillSpeed = 0.5,
  liquidThreshold = 0.3, defenseFloor = -0.9, dodgeCap = 20, flatPerTier = 1.5, hitCap = 0.35,
  iframesBase = 0, iframesMax = 1.0, projectileProbe = 1.5, projectileDistance = 3.0,
  hazardEntityTypes = { "object", "plant", "plantDrop" },
  hazardLiquids = { 2, 3, 5, 8, 41, 42, 45, 46, 47, 48, 52, 53, 58, 60 }, bossClasses = { "boss" },
  barrierDelay = 8, barrierRefillTime = 1, shieldVisualEffect = "re_trait_shield",
  thornsCooldown = 0.25, thornsProjectile = "re_strike",
  oocDelay = 5, lowHealthRegenMultiplier = 3, secondWindCooldown = 300, secondWindHeal = 0.3,
  cleanseInterval = 20, photosynthLight = 0.4, tidalLiquids = { 1, 6, 12, 73 },
  medkitPatterns = { "^heal", "heal$", "medkit", "bandage", "nanowrap", "salve", "stim" },
  onHurtCooldown = 1, calmDelay = 2,
  postHurtTime = 3, minSpeedModifier = 0.2, minGravity = 0.35, featherFallSpeed = 6, featherForce = 600,
  wallSlideSpeed = 5, wallSlideForce = 500, wallJumpSpeed = { 16, 0.9 }, wallProbe = 0.35,
  waterwalkEffect = "waterwalk", lavaLiquids = { 2, 8, 52 }, liquidWalkProbe = 3,
  glowEffect = "cook_env_glow",
  pickupEffects = { { 50, "fu_pickuprange1" }, { 100, "fu_pickuprange2" }, { 1e9, "fu_pickuprange3" } },
  petsInterval = 2, petsRange = 30, petsEffectPrefix = "cook_uti_pets_",
  senseInterval = 10, senseRadiusBase = 8, senseRadiusPerTier = 2, senseMaxMarkers = 40,
  senseProjectile = "cook_sensemarker", oreMods = {},
  negativeEffects = {}, statFallbacks = {}
}

local st = {
  active = false,
  time = 0,
  t = {},              -- owned totals: id -> value (only ids run here)
  all = {},            -- raw cookTotals
  key = nil,
  totalsTimer = 0,
  damage = false,      -- any damage-time id active
  lastDamage = -1e9,   -- st.time of the last damage taken
  lastDealt = -1e9,    -- st.time of the last damage dealt
  inflictedStep = nil,
  stillTime = 0,
  postHurt = 0,
  onHurtReady = 0,
  thornsReady = {},
  secondWindCd = 0,
  secondWindSave = 0,
  cleanseCd = 0,
  barrierOwned = 0,
  shieldVisual = 0,
  medkitTimer = 0, medkitActive = false, lastHealth = nil, healedThisTick = 0,
  airJumps = 0, glide = false, lastBuffered = false, wallDir = 0,
  timers = {},
  bossCache = {},
  effectCache = {},
  base = nil, baseTimer = 0,
  logged = {}
}
B.state = st

local C = DEFAULTS
B.C = function() return C end

local function logOnce(key, fmt, ...)
  if st.logged[key] then return end
  st.logged[key] = true
  sb.logWarn("cook: body hooks: " .. fmt, ...)
end

local function v(id) return num(st.t[id], 0) end
B.v = v

local function setOf(list)
  local s = {}
  for _, x in ipairs(list or {}) do s[x] = true end
  return s
end

local function effectExists(name)
  local c = st.effectCache[name]
  if c ~= nil then return c end
  local ok, cfg = pcall(root.effectConfig, name)
  c = ok and cfg ~= nil
  st.effectCache[name] = c
  return c
end
B.effectExists = effectExists

-- ------------------------------------------------------------------ pure maths (offline tested)

-- Summed defense: core d and conditional c (fractions). Multiplier on top of what the pipeline
-- already applied for core (reDamageTaken = 1/(1+core) - 1): the total becomes 1/(1+core+cond).
function B.defenseMultiplier(core, cond, floor)
  floor = floor or -0.9
  core = math.max(core or 0, floor)
  local total = math.max(core + (cond or 0), floor)
  return (1 + core) / (1 + total)
end

-- Conditional defense (fraction) for a classified request `ctx` and body facts `body`.
function B.conditionalDefense(t, ctx, body, cfg)
  cfg = cfg or C
  local sum = 0
  local function add(id) sum = sum + num(t[id], 0) end
  local hf = body.healthFraction or 1
  if hf < (cfg.lowHealth or 0.3) then add("def_lowhp") end
  if hf >= (cfg.fullHealth or 0.999) then add("def_fullhp") end
  if (body.stillTime or 0) >= (cfg.stillDelay or 0.5) then add("def_still") end
  if body.running then add("def_moving") end
  if body.airborne then add("def_airborne") end
  if body.inLiquid then add("def_liquid") end
  if ctx.projectile then add("def_projectile") end
  if ctx.contact then add("def_contact") end
  if ctx.boss then add("def_boss") end
  return sum / 100
end

-- Full damage multiplier from the food (pipeline's core part excluded).
function B.damageMultiplier(t, all, ctx, body, cfg)
  cfg = cfg or C
  local core = num(all.core_defense, 0) / 100
  local mult = B.defenseMultiplier(core, B.conditionalDefense(t, ctx, body, cfg), cfg.defenseFloor)
  if ctx.dot then mult = mult * math.max(0, 1 - num(t.def_dot, 0) / 100) end
  if ctx.hazard then mult = mult * math.max(0, 1 - num(t.def_hazard_dmg, 0) / 100) end
  -- env_storm: buffs.config applies it as the stat cookHazard_storm (fraction); ctx.storm carries it
  if ctx.weather then mult = mult * (1 - clamp(num(ctx.storm, num(t.env_storm, 0) / 100), -1, 0.75)) end
  return mult
end

-- Regen rate in % max health per minute.
function B.regenRate(t, body, cfg)
  cfg = cfg or C
  local rate = num(t.sus_regen, 0)
  if body.outOfCombat then rate = rate + num(t.sus_regen_ooc, 0) end
  if (body.stillTime or 0) >= (cfg.stillDelay or 0.5) then rate = rate + num(t.sus_regen_still, 0) end
  if body.sunlit then rate = rate + num(t.sus_photosynth, 0) end
  if body.inWater then rate = rate + num(t.sus_tidal, 0) end
  if rate > 0 and num(t.sus_regen_lowhp, 0) > 0 and (body.healthFraction or 1) < (cfg.lowHealth or 0.3) then
    rate = rate * (cfg.lowHealthRegenMultiplier or 3)
  end
  return rate
end

-- Movement modifiers (controlModifiers table or nil) from the mobility ids. postHurt: seconds left.
function B.movementModifiers(t, postHurt, cfg)
  cfg = cfg or C
  local mods
  local speed = num(t.mob_speed, 0)
  if (postHurt or 0) > 0 then speed = speed + num(t.mob_posthurt, 0) end
  if speed ~= 0 then
    mods = mods or {}
    mods.speedModifier = math.max(cfg.minSpeedModifier or 0.2, 1 + speed / 100)
  end
  local jump = num(t.mob_jump, 0)
  if jump ~= 0 then
    -- jump height grows with the square of the jump speed
    mods = mods or {}
    mods.airJumpModifier = math.sqrt(math.max(0.1, 1 + jump / 100))
  end
  local swim = num(t.mob_swim, 0)
  if swim ~= 0 then
    mods = mods or {}
    mods.liquidMovementModifier = math.max(cfg.minSpeedModifier or 0.2, 1 + swim / 100)
    mods.liquidJumpModifier = math.sqrt(math.max(0.1, 1 + swim / 200))
  end
  return mods
end

-- Movement parameters (controlParameters table or nil) from mob_air / mob_lowgrav. base: mcontroller.baseParameters().
function B.movementParameters(t, base, cfg)
  cfg = cfg or C
  base = base or {}
  local params
  local air = num(t.mob_air, 0)
  if air ~= 0 then
    local f = math.max(0.2, 1 + air / 100)
    params = params or {}
    if num(base.airAcceleration, 0) > 0 then
      params.airAcceleration = base.airAcceleration * f
      if num(base.airDeceleration, 0) > 0 then params.airDeceleration = base.airDeceleration * f end
      if num(base.airTurnAcceleration, 0) > 0 then params.airTurnAcceleration = base.airTurnAcceleration * f end
    elseif num(base.airForce, 0) > 0 then
      params.airForce = base.airForce * f
    end
  end
  local grav = num(t.mob_lowgrav, 0)
  if grav ~= 0 then
    params = params or {}
    params.gravityMultiplier = num(base.gravityMultiplier, 1) * math.max(cfg.minGravity or 0.35, 1 - grav / 100)
  end
  if params and next(params) == nil then params = nil end
  return params
end

-- Stat modifiers from cfg.statFallbacks for the owned totals.
function B.fallbackModifiers(t, fallbacks)
  local mods = {}
  local ids = {}
  for id in pairs(fallbacks or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local val = num(t[id], 0)
    if val ~= 0 then
      for _, f in ipairs(fallbacks[id]) do
        if f.op == "flag" then
          if val > 0 then mods[#mods + 1] = { stat = f.stat, amount = 1 } end
        elseif f.op == "multiplier" then
          mods[#mods + 1] = { stat = f.stat, effectiveMultiplier = math.max(num(f.min, 0.05), 1 + val * num(f.scale, 0.01)) }
        else
          mods[#mods + 1] = { stat = f.stat, amount = val * num(f.scale, 0.01) }
        end
      end
    end
  end
  return mods
end

-- Scales the durations of negative effects in a damage request's statusEffects list in place.
-- defaultDuration(name) -> seconds or nil for string entries.
function B.scaleStatusEffects(list, reduction, negative, defaultDuration)
  if type(list) ~= "table" then return end
  local f = math.max(0, 1 - reduction / 100)
  for i, e in ipairs(list) do
    local name = type(e) == "string" and e or (type(e) == "table" and e.effect)
    if type(name) == "string" and negative[name] then
      if type(e) == "string" then
        local d = defaultDuration and defaultDuration(name)
        if d then list[i] = { effect = name, duration = d * f } end
      elseif type(e.duration) == "number" then
        e.duration = e.duration * f
      else
        local d = defaultDuration and defaultDuration(name)
        if d then e.duration = d * f end
      end
    end
  end
end

-- ------------------------------------------------------------------ totals

local function refreshTotals(force)
  local all = CS.totals()
  local parts = {}
  for id, val in pairs(all) do parts[#parts + 1] = tostring(id) .. "=" .. tostring(val) end
  table.sort(parts)
  local key = table.concat(parts, ";")
  if not force and key == st.key then return false end
  st.key = key
  st.all = all
  local t = {}
  local defs = CS.defs()
  for _, id in ipairs(B.IDS) do
    local val = num(all[id], 0)
    if val ~= 0 and CS.runsHook(id, defs) then t[id] = val end
  end
  st.t = t
  st.damage = false
  for _, id in ipairs(B.DAMAGE_IDS) do
    if t[id] then st.damage = true break end
  end
  if num(all.env_storm, 0) ~= 0 then st.damage = true end   -- applied as a stat, read in B.before
  -- core_defense alone is handled by the pipeline (reDamageTaken); the wrapper only needs it with conditions
  if not t.shd_barrier and st.barrierOwned > 0 and status.isResource("damageAbsorption") then
    status.setResource("damageAbsorption", math.max(0, status.resource("damageAbsorption") - st.barrierOwned))
    st.barrierOwned = 0
  end
  B.applyPersistent()
  return true
end
B.refreshTotals = refreshTotals

-- Persistent category: stat fallbacks + the glow effect.
function B.applyPersistent()
  local mods = B.fallbackModifiers(st.t, C.statFallbacks)
  if v("env_glow") > 0 and effectExists(C.glowEffect) then
    -- the queue already adds it when buffs.config applies env_glow as an "effect"
    local def = CS.defs().env_glow
    local queued = false
    for _, a in ipairs(def and def.apply or {}) do
      if a.kind == "effect" then
        local name = tostring(a.effect or a.name or "env_glow")
        if name:sub(1, 5) ~= "cook_" then name = "cook_" .. name end
        if name == C.glowEffect then queued = true end
      end
    end
    if not queued then mods[#mods + 1] = C.glowEffect end
  end
  if #mods > 0 then
    status.setPersistentEffects(B.CATEGORY, mods)
  else
    status.clearPersistentEffects(B.CATEGORY)
  end
end

-- ------------------------------------------------------------------ body facts

local function vmag(x, y) return math.sqrt(x * x + y * y) end

local function contains(list, x)
  for _, y in ipairs(list or {}) do if y == x then return true end end
  return false
end

function B.body()
  local b = {}
  local hp, maxHp = status.resource("health"), status.resourceMax("health")
  b.health, b.maxHealth = hp, maxHp
  b.healthFraction = (maxHp and maxHp > 0) and hp / maxHp or 1
  b.onGround = mcontroller.onGround()
  local vel = mcontroller.velocity()
  b.vx, b.vy = vel[1], vel[2]
  local liquid = mcontroller.liquidPercentage() or 0
  b.liquid = liquid
  b.liquidId = liquid > 0.01 and mcontroller.liquidId() or nil
  b.inLiquid = liquid >= C.liquidThreshold
  b.inWater = b.inLiquid and contains(C.tidalLiquids, b.liquidId)
  b.running = b.onGround and (mcontroller.running() or math.abs(b.vx) > 9)
  b.airborne = not b.onGround and not b.inLiquid and not mcontroller.zeroG() and mcontroller.anchorState() == nil
  b.stillTime = st.stillTime
  b.outOfCombat = st.time - st.lastDamage >= C.oocDelay
  return b
end

local function sunlit()
  local pos = mcontroller.position()
  if world.underground(pos) then return false end
  if world.timeOfDay() >= 0.5 then return false end
  local ok, light = pcall(world.lightLevel, { math.floor(pos[1]), math.floor(pos[2]) })
  return ok and type(light) == "number" and light >= C.photosynthLight
end

-- ------------------------------------------------------------------ damage classification

function B.isBoss(src, etype)
  if etype ~= "monster" then return false end
  local cached = st.bossCache[src]
  if cached ~= nil then return cached end
  local boss = false
  pcall(function()
    local params = root.monsterParameters(world.monsterType(src))
    boss = params ~= nil and contains(C.bossClasses, params.monsterClass)
  end)
  st.bossCache[src] = boss
  return boss
end

-- dr: damage request. Returns ctx { selfDamage, falling, dot, hazard, weather, projectile, contact, boss, src }.
function B.classify(dr)
  local selfId = entity.id()
  local src = dr.sourceEntityId
  local sd = dr.sourceData
  local c = { src = src }
  c.falling = dr.damageSourceKind == "falling"
  c.selfDamage = src == selfId
  c.environment = (src == nil or src == 0) and not c.selfDamage
  c.dot = (type(sd) == "table" and sd.dot == true) or (c.selfDamage and not c.falling)
  local liquid = mcontroller.liquidPercentage() or 0
  local inHazardLiquid = liquid > 0.1 and contains(C.hazardLiquids, mcontroller.liquidId())
  c.hazard = c.falling or (c.selfDamage and inHazardLiquid) or dr.damageType == "Environment"
  c.weather = c.environment
  if not c.selfDamage and not c.environment then
    local ok, etype = pcall(world.entityType, src)
    etype = ok and etype or nil
    if etype and contains(C.hazardEntityTypes, etype) then c.hazard = true end
    if etype == "monster" or etype == "npc" or etype == "player" then
      c.actor = true
      c.boss = B.isBoss(src, etype)
      local sp = dr.sourcePosition
      if type(sp) == "table" and (sp[1] ~= 0 or sp[2] ~= 0) then
        local projectile = false
        local okQ, found = pcall(world.entityQuery, sp, C.projectileProbe, { includedTypes = { "projectile" } })
        if okQ and type(found) == "table" and #found > 0 then projectile = true end
        if not projectile then
          local okP, ep = pcall(world.entityPosition, src)
          if okP and type(ep) == "table" then
            local d = world.distance(sp, ep)
            if vmag(d[1], d[2]) > C.projectileDistance then projectile = true end
          end
        end
        c.projectile = projectile
        c.contact = not projectile
      end
    elseif etype == "projectile" then
      c.projectile = true
    end
  end
  return c
end

-- ------------------------------------------------------------------ healing and shields

-- Adds `amount` health; overflow becomes shield with shd_overheal. Returns the health added.
function B.heal(amount)
  if amount <= 0 then return 0 end
  local hp, maxHp = status.resource("health"), status.resourceMax("health")
  local room = math.max(0, maxHp - hp)
  local add = math.min(room, amount)
  if add > 0 then status.modifyResource("health", add) end
  st.healedThisTick = st.healedThisTick + add
  local over = amount - add
  if over > 0 then B.overheal(over) end
  return add
end

function B.overheal(amount)
  local cap = v("shd_overheal")
  if cap <= 0 or amount <= 0 or not status.isResource("damageAbsorption") then return 0 end
  local maxHp = status.resourceMax("health")
  local pool = status.resource("damageAbsorption")
  local limit = cap / 100 * maxHp + math.max(0, v("shd_barrier")) / 100 * maxHp
  local add = math.min(amount, limit - pool)
  if add <= 0 then return 0 end
  status.setResource("damageAbsorption", pool + add)
  st.shieldVisual = 1
  return add
end

local function updateBarrier(dt)
  if not status.isResource("damageAbsorption") then return end
  local pool = status.resource("damageAbsorption")
  local barrier = v("shd_barrier")
  if barrier <= 0 then
    if st.barrierOwned > 0 then
      status.setResource("damageAbsorption", math.max(0, pool - st.barrierOwned))
      st.barrierOwned = 0
    end
    return
  end
  local target = barrier / 100 * status.resourceMax("health")
  st.barrierOwned = math.min(st.barrierOwned, pool)
  if pool < target and st.time - st.lastDamage >= C.barrierDelay then
    local add = math.min(target - pool, target * dt / math.max(C.barrierRefillTime, 0.01))
    status.setResource("damageAbsorption", pool + add)
    st.barrierOwned = st.barrierOwned + add
  end
  if status.resource("damageAbsorption") > 0 then st.shieldVisual = 1 end
end

-- ------------------------------------------------------------------ damage wrapper parts

local function negativeSet()
  if st.negative then return st.negative end
  local s = setOf(C.negativeEffects)
  if type(cookQueue) == "table" and type(cookQueue.CLEANSE) == "table" then
    for _, n in ipairs(cookQueue.CLEANSE) do s[n] = true end
  end
  st.negative = s
  return s
end
B.negativeSet = negativeSet

local function defaultDuration(name)
  local ok, cfg = pcall(root.effectConfig, name)
  if ok and type(cfg) == "table" then return num(cfg.defaultDuration, nil) end
  return nil
end

function B.before(dr)
  local t = st.t
  local ctx = B.classify(dr)
  ctx.healthBefore = status.resource("health")
  ctx.maxHealth = status.resourceMax("health")
  ctx.rawDamage = type(dr.damage) == "number" and dr.damage or 0

  if v("def_statusdur") ~= 0 and type(dr.statusEffects) == "table" then
    B.scaleStatusEffects(dr.statusEffects, v("def_statusdur"), negativeSet(), defaultDuration)
  end
  if dr.damageType == "Status" or dr.damageType == "NoDamage" or dr.damageSourceKind == "applystatus"
      or type(dr.damage) ~= "number" or dr.damage <= 0 then
    ctx.skip = true
    return ctx
  end

  local dodge = v("def_dodge")
  if dodge > 0 and not ctx.selfDamage and not ctx.falling and not ctx.dot then
    if math.random() < math.min(dodge, C.dodgeCap) / 100 then
      ctx.dodged = true
      return ctx
    end
  end

  if ctx.weather then ctx.storm = CS.fraction("env_storm", "cookHazard_storm", st.all) end
  local body = B.body()
  local mult = B.damageMultiplier(t, st.all, ctx, body, C)
  local dmg = dr.damage * mult
  local flat = v("def_flat")
  if flat > 0 and not ctx.dot and not ctx.selfDamage then
    dmg = math.max(0, dmg - C.flatPerTier * flat)
  end
  ctx.multiplier = ctx.rawDamage > 0 and dmg / ctx.rawDamage or 1
  dr.damage = dmg
  return ctx
end

function B.dodgeNotification(dr)
  return {{
    sourceEntityId = dr.sourceEntityId,
    targetEntityId = entity.id(),
    position = mcontroller.position(),
    damageDealt = 0,
    healthLost = 0,
    hitType = "ShieldHit",
    damageSourceKind = "shield",
    targetMaterialKind = status.statusProperty("targetMaterialKind"),
    negated = true,
    cookDodged = true
  }}
end

local function survive(notes, hpNow, hitType)
  for _, n in ipairs(notes) do
    if type(n) == "table" and (n.hitType == "kill" or n.hitType == "Kill") then n.hitType = hitType or "Hit" end
  end
end

function B.after(ctx, dr, notes)
  local lost, dealt = 0, 0
  for _, n in ipairs(notes) do
    if type(n) == "table" then
      lost = lost + num(n.healthLost, 0)
      dealt = dealt + num(n.damageDealt, 0)
    end
  end
  if lost > 0 or dealt > 0 then st.lastDamage = st.time end
  if not ctx or ctx.skip then return end
  local maxHp = ctx.maxHealth or status.resourceMax("health")

  -- def_hitcap: no single hit (DoT ticks excluded) takes more than hitCap of max health
  if v("def_hitcap") > 0 and not ctx.dot and maxHp > 0 then
    local cap = C.hitCap * maxHp
    if lost > cap then
      local refund = lost - cap
      status.modifyResource("health", refund)
      local left = refund
      for _, n in ipairs(notes) do
        if type(n) == "table" and left > 0 then
          local r = math.min(left, num(n.healthLost, 0))
          n.healthLost = num(n.healthLost, 0) - r
          left = left - r
        end
      end
      lost = cap
      if status.resourcePositive("health") then survive(notes, nil, dr.hitType) end
    end
  end

  -- sus_secondwind: a lethal hit leaves 1 HP + heal, cooldown
  if v("sus_secondwind") > 0 and st.secondWindCd <= 0 and ctx.healthBefore > 0
      and not status.resourcePositive("health") then
    status.setResource("health", 1)
    B.heal(C.secondWindHeal * maxHp)
    st.secondWindCd = C.secondWindCooldown
    pcall(status.setStatusProperty, "cookSecondWindCooldown", st.secondWindCd)
    survive(notes, nil, dr.hitType)
    pcall(status.addEphemeralEffect, C.shieldVisualEffect, 1)
  end

  if ctx.dot or lost <= 0 then return end

  -- def_iframes: extra invulnerability on top of the player script's (shared `self`)
  local iframes = v("def_iframes")
  if iframes > 0 and type(self) == "table" and self.hitInvulnerabilityTime ~= nil then
    if iframes > 3 then iframes = iframes / 10 end   -- tolerate "tenths" units
    self.hitInvulnerabilityTime = math.min(C.iframesMax, math.max(self.hitInvulnerabilityTime, C.iframesBase) + iframes)
  end

  -- en_onhurt
  local energy = v("en_onhurt")
  if energy ~= 0 and st.time >= st.onHurtReady and status.isResource("energy") then
    st.onHurtReady = st.time + C.onHurtCooldown
    status.modifyResource("energy", energy)
  end

  -- mob_posthurt
  if v("mob_posthurt") ~= 0 then st.postHurt = C.postHurtTime end

  -- shd_thorns: reflect part of contact / melee damage
  local thorns = v("shd_thorns")
  if thorns > 0 and ctx.contact and ctx.src and st.time >= (st.thornsReady[ctx.src] or 0) then
    st.thornsReady[ctx.src] = st.time + C.thornsCooldown
    local ok, pos = pcall(world.entityPosition, ctx.src)
    if ok and type(pos) == "table" then
      pcall(world.spawnProjectile, C.thornsProjectile, pos, entity.id(), { 0, 0 }, false, {
        power = ctx.rawDamage * thorns / 100,
        powerMultiplier = 1,
        damageKind = "default",
        damageRepeatGroup = "cook_thorns_" .. tostring(ctx.src),
        damageRepeatTimeout = C.thornsCooldown,
        statusEffects = jarray and jarray() or {}
      })
    end
  end
end

-- ------------------------------------------------------------------ per-tick parts

local function timer(name, interval, dt)
  local x = (st.timers[name] or 0) - dt
  if x <= 0 then
    st.timers[name] = interval
    return true
  end
  st.timers[name] = x
  return false
end

local function updateSustain(dt, body)
  local rate = B.regenRate(st.t, {
    outOfCombat = body.outOfCombat, stillTime = body.stillTime, healthFraction = body.healthFraction,
    sunlit = v("sus_photosynth") ~= 0 and sunlit() or false, inWater = body.inWater
  })
  local maxHp = body.maxHealth
  if rate > 0 then
    local bonus = math.max(0, 1 + status.stat("healingBonus"))
    B.heal(rate / 100 / 60 * maxHp * dt * bonus)
  elseif rate < 0 then
    -- negative regen (trade-off) never kills
    local hp = status.resource("health")
    local loss = math.min(-rate / 100 / 60 * maxHp * dt, math.max(0, hp - 1))
    if loss > 0 then status.modifyResource("health", -loss) end
  end
  -- sus_regen_lowhp also triples the healthRegen stat (other regen effects)
  if v("sus_regen_lowhp") > 0 and body.healthFraction < C.lowHealth then
    local r = status.stat("healthRegen")
    if r > 0 then B.heal(r * (C.lowHealthRegenMultiplier - 1) * dt) end
  end
  -- shd_overheal: regen from other effects while at full health
  if v("shd_overheal") > 0 and body.health >= maxHp then
    local r = status.stat("healthRegen")
    if r > 0 then B.overheal(r * dt) end
  end
end

local function updateMedkit(dt)
  local bonus = v("sus_medkit")
  if bonus == 0 then st.lastHealth = nil return end
  if timer("medkit", 0.25, dt) then
    st.medkitActive = false
    local ok, list = pcall(status.activeUniqueStatusEffectSummary)
    if ok and type(list) == "table" then
      for _, e in ipairs(list) do
        local name = type(e) == "table" and e[1] or e
        if type(name) == "string" then
          for _, p in ipairs(C.medkitPatterns) do
            if name:find(p) then st.medkitActive = true break end
          end
        end
        if st.medkitActive then break end
      end
    end
  end
  local hp = status.resource("health")
  if st.medkitActive and st.lastHealth then
    local gained = hp - st.lastHealth - st.healedThisTick
    if gained > 0 then B.heal(gained * bonus / 100) end
  end
end

local function updateCleanse(dt)
  if st.cleanseCd > 0 then st.cleanseCd = st.cleanseCd - dt return end
  if v("sus_cleanse") <= 0 or not timer("cleanse", 0.5, dt) then return end
  local ok, list = pcall(status.activeUniqueStatusEffectSummary)
  if not ok or type(list) ~= "table" then return end
  local neg = negativeSet()
  for _, e in ipairs(list) do
    local name = type(e) == "table" and e[1] or e
    if type(name) == "string" and neg[name] then
      status.removeEphemeralEffect(name)
      st.cleanseCd = C.cleanseInterval
      return
    end
  end
end

local function updateEnergy(dt, body)
  if not status.isResource("energy") then return end
  local still = v("en_still")
  if still ~= 0 and body.stillTime >= C.stillDelay then status.modifyResource("energy", still * dt) end
  local calm = v("en_calm")
  if calm ~= 0 then
    local ok, notes, step = pcall(status.inflictedDamageSince, st.inflictedStep)
    if ok then
      st.inflictedStep = step
      if type(notes) == "table" then
        for _, n in ipairs(notes) do
          if type(n) == "table" and num(n.damageDealt, 0) > 0 and n.targetEntityId ~= entity.id() then
            st.lastDealt = st.time
          end
        end
      end
    end
    if st.time - st.lastDealt >= C.calmDelay then status.modifyResource("energy", calm * dt) end
  end
end

local function baseParameters(dt)
  st.baseTimer = st.baseTimer - dt
  if not st.base or st.baseTimer <= 0 then
    local ok, p = pcall(mcontroller.baseParameters)
    st.base = ok and type(p) == "table" and p or {}
    st.baseTimer = 5
  end
  return st.base
end

local function wallDirection()
  local bb = mcontroller.boundBox()
  local pos = mcontroller.position()
  local probe = C.wallProbe
  for _, d in ipairs({ mcontroller.facingDirection(), -mcontroller.facingDirection() }) do
    local x0 = d > 0 and (pos[1] + bb[3]) or (pos[1] + bb[1] - probe)
    local rect = { x0, pos[2] + bb[2] + 0.5, x0 + probe, pos[2] + bb[4] - 0.5 }
    if world.rectTileCollision(rect, { "Block", "Dynamic", "Slippery" }) then
      if d == mcontroller.facingDirection() then return d end
      return 0
    end
  end
  return 0
end

local function updateJumps(dt, body, base)
  local double, feather, wall = v("mob_doublejump"), v("mob_feather"), v("mob_wallcling")
  if double <= 0 and feather <= 0 and wall <= 0 then return end
  local inAir = not body.onGround and body.liquid < 0.3 and not mcontroller.zeroG() and mcontroller.anchorState() == nil
  if not inAir then
    st.airJumps = math.max(0, math.floor(double + 0.5))
    st.glide = false
    st.wallDir = 0
    st.lastBuffered = mcontroller.jumpBuffered()
    return
  end
  local buffered = mcontroller.jumpBuffered()
  local pressed = buffered and not st.lastBuffered and mcontroller.airTime() > 0.05
  st.lastBuffered = buffered
  local jumpSpeed = 42
  if type(base.airJumpProfile) == "table" and num(base.airJumpProfile.jumpSpeed, 0) > 0 then jumpSpeed = base.airJumpProfile.jumpSpeed end

  st.wallDir = 0
  if wall > 0 and body.vy < 0 then
    st.wallDir = wallDirection()
    if st.wallDir ~= 0 and body.vy < -C.wallSlideSpeed then
      mcontroller.controlApproachYVelocity(-C.wallSlideSpeed, C.wallSlideForce)
    end
  end

  if pressed then
    if st.wallDir ~= 0 then
      mcontroller.setVelocity({ -st.wallDir * C.wallJumpSpeed[1], jumpSpeed * C.wallJumpSpeed[2] })
      st.glide = false
      return
    elseif st.airJumps > 0 then
      st.airJumps = st.airJumps - 1
      mcontroller.setYVelocity(jumpSpeed)
      st.glide = false
      return
    elseif feather > 0 then
      st.glide = not st.glide
    end
  end
  if st.glide and body.vy < -C.featherFallSpeed then
    mcontroller.controlApproachYVelocity(-C.featherFallSpeed, C.featherForce)
  end
end

local function updateLiquidWalk(dt, body)
  local water, lava = v("mob_waterwalk") > 0, v("mob_lavawalk") > 0
  if not water and not lava then return end
  if not timer("liquidwalk", 0.25, dt) then return end
  local pos = mcontroller.position()
  local okL, liquid = pcall(world.liquidAt, { pos[1], pos[2] - C.liquidWalkProbe })
  local id = body.liquidId
  if okL and type(liquid) == "table" then id = liquid[1] end
  if not id then return end
  local isLava = contains(C.lavaLiquids, id)
  if (isLava and not lava) or (not isLava and not water) then return end
  if effectExists(C.waterwalkEffect) then
    status.addEphemeralEffect(C.waterwalkEffect, 0.5)
  end
end

local function updateMovement(dt, body)
  if st.postHurt > 0 then st.postHurt = st.postHurt - dt end
  local mods = B.movementModifiers(st.t, st.postHurt)
  if mods then mcontroller.controlModifiers(mods) end
  local base = baseParameters(dt)
  local params = B.movementParameters(st.t, base)
  -- liquid walking without the FU effect: buoyant on the surface of an allowed liquid
  if not effectExists(C.waterwalkEffect) and body.liquidId and body.liquid > 0.001 then
    local isLava = contains(C.lavaLiquids, body.liquidId)
    if (isLava and v("mob_lavawalk") > 0) or (not isLava and v("mob_waterwalk") > 0) then
      params = params or {}
      params.liquidBuoyancy, params.liquidFriction, params.liquidForce, params.minimumLiquidPercentage = 3.2, 0, 100, 0.01
    end
  end
  if params then mcontroller.controlParameters(params) end
  updateJumps(dt, body, base)
  updateLiquidWalk(dt, body)
end

local function updatePickup(dt)
  local val = v("uti_pickup")
  if val <= 0 or not timer("pickup", 1, dt) then return end
  for _, e in ipairs(C.pickupEffects) do
    if val < e[1] then
      if effectExists(e[2]) then status.addEphemeralEffect(e[2], 2) end
      return
    end
  end
end

local function updatePets(dt)
  local val = v("uti_pets")
  if val <= 0 or not timer("pets", C.petsInterval, dt) then return end
  local n = clamp(math.floor(val / 10 + 0.5), 1, 10)
  local name = C.petsEffectPrefix .. n
  if not effectExists(name) then return end
  local me = entity.id()
  local okT, myTeam = pcall(world.entityDamageTeam, me)
  local pos = mcontroller.position()
  local ok, ids = pcall(world.entityQuery, pos, C.petsRange, { includedTypes = { "monster", "npc" } })
  if not ok or type(ids) ~= "table" then return end
  for _, id in ipairs(ids) do
    local okD, team = pcall(world.entityDamageTeam, id)
    if okD and type(team) == "table" and team.type == "friendly"
        and (not okT or type(myTeam) ~= "table" or myTeam.team == nil or team.team == myTeam.team) then
      pcall(world.sendEntityMessage, id, "applyStatusEffect", name, C.petsInterval + 1, me)
    end
  end
end

local function updateSense(dt)
  local tier = v("uti_sense")
  if tier <= 0 or not timer("sense", C.senseInterval, dt) then return end
  local ores = st.oreSet or setOf(C.oreMods)
  st.oreSet = ores
  local pos = mcontroller.position()
  local r = C.senseRadiusBase + C.senseRadiusPerTier * tier
  local markers = 0
  for dx = -r, r do
    for dy = -r, r do
      if dx * dx + dy * dy <= r * r then
        local p = { math.floor(pos[1]) + dx, math.floor(pos[2]) + dy }
        local okM, mod = pcall(world.mod, p, "foreground")
        if okM and type(mod) == "string" and (ores[mod] or mod:find("ore$")) then
          pcall(world.spawnProjectile, C.senseProjectile, { p[1] + 0.5, p[2] + 0.5 }, entity.id(), { 0, 0 }, false, {})
          markers = markers + 1
          if markers >= C.senseMaxMarkers then return end
        end
      end
    end
  end
end

local function updateShieldVisual(dt)
  if st.shieldVisual > 0 and timer("shieldvisual", 0.5, dt) then
    if status.isResource("damageAbsorption") and status.resource("damageAbsorption") > 0 and effectExists(C.shieldVisualEffect) then
      status.addEphemeralEffect(C.shieldVisualEffect, 1)
    else
      st.shieldVisual = 0
    end
  end
end

-- thornsReady (per attacker) and bossCache (per source id) would grow forever in long sessions
local function pruneCaches(dt)
  if not timer("prune", 30, dt) then return end
  for id, ready in pairs(st.thornsReady) do
    if ready < st.time then st.thornsReady[id] = nil end
  end
  local n = 0
  for _ in pairs(st.bossCache) do n = n + 1 end
  if n > 64 then st.bossCache = {} end
end

function B.update(dt)
  st.time = st.time + dt
  pruneCaches(dt)
  st.healedThisTick = 0
  st.totalsTimer = st.totalsTimer - dt
  if st.totalsTimer <= 0 then
    st.totalsTimer = C.totalsInterval
    refreshTotals(false)
  end
  if st.secondWindCd > 0 then
    st.secondWindCd = st.secondWindCd - dt
    st.secondWindSave = st.secondWindSave - dt
    if st.secondWindSave <= 0 or st.secondWindCd <= 0 then
      st.secondWindSave = 5
      pcall(status.setStatusProperty, "cookSecondWindCooldown", math.max(0, st.secondWindCd))
    end
  end
  if next(st.t) == nil then return end
  if not status.resourcePositive("health") then return end

  local body = B.body()
  if body.onGround and vmag(body.vx, body.vy) < C.stillSpeed then
    st.stillTime = st.stillTime + dt
  else
    st.stillTime = 0
  end
  body.stillTime = st.stillTime

  updateSustain(dt, body)
  updateMedkit(dt)
  updateBarrier(dt)
  updateCleanse(dt)
  updateEnergy(dt, body)
  updateMovement(dt, body)
  updatePickup(dt)
  updatePets(dt)
  updateSense(dt)
  updateShieldVisual(dt)
  st.lastHealth = status.resource("health")
end

function B.init()
  local ok, kind = pcall(entity.entityType)
  st.active = ok and kind == "player"
  if not st.active then return end
  C = CS.config(DEFAULTS)
  st.secondWindCd = num(status.statusProperty("cookSecondWindCooldown", 0), 0)
  message.setHandler("cook.heal", function(_, isLocal, fraction)
    if not isLocal then return false end
    return B.heal(num(fraction, 0) * status.resourceMax("health"))
  end)
  message.setHandler("cook.bodyInfo", function()
    return { totals = st.t, damage = st.damage, stillTime = st.stillTime, lastDamage = st.lastDamage,
             time = st.time, secondWindCooldown = st.secondWindCd, barrierOwned = st.barrierOwned,
             airJumps = st.airJumps, glide = st.glide, wallDir = st.wallDir, postHurt = st.postHurt }
  end)
  pcall(status.clearPersistentEffects, B.CATEGORY)
  refreshTotals(true)
end

-- ------------------------------------------------------------------ wrapping

local bodyOriginalInit = init
local bodyOriginalUpdate = update
local bodyOriginalApply = applyDamageRequest

function init(...)
  if bodyOriginalInit then bodyOriginalInit(...) end
  local ok, err = pcall(B.init)
  if not ok then
    st.active = false
    sb.logWarn("cook: body hooks init failed: %s", tostring(err))
  end
end

function update(dt, ...)
  if bodyOriginalUpdate then bodyOriginalUpdate(dt, ...) end
  if st.active then
    local ok, err = pcall(B.update, dt or script.updateDt())
    if not ok then logOnce("update:" .. tostring(err), "update failed: %s", tostring(err)) end
  end
end

if bodyOriginalApply then
  function applyDamageRequest(damageRequest)
    if not st.active then return bodyOriginalApply(damageRequest) end
    local ctx
    if st.damage then
      local ok, c = pcall(B.before, damageRequest)
      if ok then ctx = c else logOnce("before:" .. tostring(c), "damage (before) failed: %s", tostring(c)) end
      if ctx and ctx.dodged then
        local okN, notes = pcall(B.dodgeNotification, damageRequest)
        if okN then return notes end
        return {}
      end
    end
    local notes = bodyOriginalApply(damageRequest)
    if type(notes) == "table" then
      local ok, err = pcall(B.after, ctx, damageRequest, notes)
      if not ok then logOnce("after:" .. tostring(err), "damage (after) failed: %s", tostring(err)) end
    end
    return notes
  end
end
