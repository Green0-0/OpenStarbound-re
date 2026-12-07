-- Cooking overhaul: TARGET side of the weapon food buffs (system trait "cook_food").
-- Loaded on demand by /scripts/re/damagepipeline.lua inside the status controller of the
-- entity that was hit (listed as the targetScript of /re/traits/cook_food.retrait).
-- Only registers handlers; never defines globals. Reference: doc/cooking-overhaul/runtime.md
-- section "Weapon hooks".
--
--   modifier "cook_target": situational damage that depends on the target (sit_creatures,
--     sit_npcs, sit_bosses, sit_fresh_target, sit_execute, sit_close, sit_far, sit_firsthit,
--     sit_ramp, sit_debuffed) and off_anti_<element>. All bonuses are fractions, summed into
--     one multiplier 1 + sum (one "food" layer). `crit = true` marks the hit "stronghit".
--   effect "cook_proc": the target-applied procs, `p = { key = chance 0..1 }`, each rolled
--     on its own for every direct hit. Magnitudes are fixed (buffs.md mode C).

cookTarget = cookTarget or {}

local C = {
  closeRange = 5, closeFade = 0.05,       -- sit_close: full within 5 blocks, then -5 pp per block
  farRange = 15, farRamp = 0.05,          -- sit_far: +5 pp per block beyond 15, up to the value
  fresh = 0.9, execute = 0.3,
  rampMax = 10, rampGap = 2.0,            -- sit_ramp: hits on this target with no gap > 2 s
  debuffEffects = { "re_slow", "re_trait_freeze", "re_trait_fear", "re_trait_mark", "burning", "frostslow",
                    "cook_root", "cook_blind", "stun", "weakpoison", "electrified" },
  burn = { fraction = 0.3, duration = 3, interval = 0.5, damageKind = "fire" },
  poison = { fraction = 0.2, duration = 5, interval = 0.5, damageKind = "poison", max = 5 },
  bleed = { fraction = 0.5, duration = 5, interval = 0.5, damageKind = "default" },
  radiate = { fraction = 0.25, duration = 4, interval = 0.5, damageKind = "poison", taken = 0.10 },
  chill = { slow = 0.2, duration = 2 },
  sticky = { slow = 0.35, duration = 3 },
  freeze = { duration = 0.5, cooldown = 2 },
  fear = { duration = 2 },
  stun = { duration = 0.3, cooldown = 3 },
  entangle = { duration = 1, cooldown = 4 },
  mark = { perStack = 0.03, max = 10, duration = 5 },
  corrode = { taken = 0.15, duration = 4 },
  blind = { duration = 3 }
}
cookTarget.C = C

-- Element affinity. A target is attuned to an element when it resists that element clearly
-- MORE than it resists the others: <element>Resistance >= attuneMin and at least attuneMargin
-- above its lowest resistance among physical/fire/ice/electric/poison. "Resistance > 0" is not
-- enough: Frackin' Universe gives most monsters (poptops included) a flat 0.1 to every element.
-- Vanilla elemental monsters / guardians (+0.5 to their own element) still qualify.
C.attuneMin, C.attuneMargin = 0.25, 0.2
C.baseElements = { "physical", "fire", "ice", "electric", "poison" }

function cookTarget.attuned(el)
  local r = status.stat(el .. "Resistance")
  if r < C.attuneMin then return false end
  local low = math.huge
  for _, other in ipairs(C.baseElements) do
    if other ~= el then low = math.min(low, status.stat(other .. "Resistance")) end
  end
  if low == math.huge then low = 0 end
  return r >= low + C.attuneMargin
end

local function now()
  local ok, t = pcall(world.time)
  return ok and t or 0
end

local function scratch(ctx, key)
  local s = ctx.state[key]
  if not s then
    s = {}
    ctx.state[key] = s
  end
  return s
end

function cookTarget.debuffed(ctx)
  if status.stat("reSlow") > 0 then return true end
  local marks = ctx and ctx.state.cookUntil
  if marks then
    local t = now()
    for _, untilT in pairs(marks) do
      if untilT > t then return true end
    end
  end
  for _, name in ipairs(C.debuffEffects) do
    local ok, on = pcall(status.uniqueStatusEffectActive, name)
    if ok and on then return true end
  end
  return false
end

reTarget.modifier("cook_target", function(e, ctx)
  local bonus = 0
  local tt = ctx.targetType
  if e.c and tt == "creature" then bonus = bonus + e.c end
  if e.n and tt == "npc" then bonus = bonus + e.n end
  if e.b and ctx.boss then bonus = bonus + e.b end
  if e.fr and ctx.healthFraction > C.fresh then bonus = bonus + e.fr end
  if e.ex and ctx.healthFraction < C.execute then bonus = bonus + e.ex end
  if e.cl then
    local d = reTarget.distance(ctx)
    local mag = math.abs(e.cl)
    local v = d <= C.closeRange and mag or math.max(0, mag - C.closeFade * (d - C.closeRange))
    bonus = bonus + (e.cl < 0 and -v or v)
  end
  if e.fa then
    local d = reTarget.distance(ctx)
    local mag = math.abs(e.fa)
    local v = math.min(mag, math.max(0, C.farRamp * (d - C.farRange)))
    bonus = bonus + (e.fa < 0 and -v or v)
  end
  if e.fh and ctx.firstHit then bonus = bonus + e.fh end
  if e.rp then
    -- consecutive hits of this weapon on this target (gap <= rampGap); the bonus uses the
    -- hits BEFORE this one (first hit +0, 11th and later +10 stacks)
    local ramps = scratch(ctx, "cookRamp")
    local key = tostring(ctx.sourceData.weapon)
    local r = ramps[key]
    local t = now()
    if not r or t - r.t > C.rampGap then r = { n = 0, t = t } ramps[key] = r end
    bonus = bonus + e.rp * math.min(r.n, C.rampMax)
    r.n, r.t = r.n + 1, t
  end
  if e.db and cookTarget.debuffed(ctx) then bonus = bonus + e.db end
  if type(e.an) == "table" then
    for el, v in pairs(e.an) do
      if cookTarget.attuned(el) then bonus = bonus + v end
    end
  end
  if e.crit and type(ctx.request) == "table" then ctx.request.hitType = "stronghit" end
  return math.max(0, 1 + bonus)
end)

-- ------------------------------------------------------------------ procs

local function markUntil(ctx, key, seconds)
  scratch(ctx, "cookUntil")[key] = now() + seconds
end

local function dot(ctx, result, spec, tag)
  reTarget.effects.dot({ fraction = spec.fraction, duration = spec.duration, interval = spec.interval,
                         damageKind = spec.damageKind, tag = tag }, ctx, result)
end

local function stack(ctx, result, id, max, duration, stats, effect, bossImmune)
  reTarget.effects.stack({ id = id, max = max, duration = duration, stats = stats, effect = effect,
                           bossImmune = bossImmune }, ctx, result)
end

local PROCS = {}

function PROCS.burn(ctx, result)
  dot(ctx, result, C.burn, "cook_burn")
  markUntil(ctx, "burn", C.burn.duration)
end

function PROCS.chill(ctx, result)
  if ctx.boss then return end
  stack(ctx, result, "cook_chill", 1, C.chill.duration, { reSlow = C.chill.slow }, "re_slow")
end

function PROCS.sticky(ctx, result)
  if ctx.boss then return end
  stack(ctx, result, "cook_sticky", 1, C.sticky.duration, { reSlow = C.sticky.slow }, "re_slow")
end

function PROCS.freeze(ctx, result)
  if ctx.boss or not reTarget.cooldown("cook_freeze", C.freeze.cooldown) then return end
  status.addEphemeralEffect("re_trait_freeze", C.freeze.duration, ctx.sourceId)
end

function PROCS.fear(ctx, result)
  if ctx.boss or not ctx.firstHit then return end
  if ctx.targetType ~= "creature" and ctx.targetType ~= "npc" then return end
  status.addEphemeralEffect("re_trait_fear", C.fear.duration, ctx.sourceId)
end

function PROCS.stun(ctx, result)
  if ctx.boss or not reTarget.cooldown("cook_stun", C.stun.cooldown) then return end
  if status.isResource("stunned") then
    status.setResource("stunned", math.max(status.resource("stunned"), C.stun.duration))
  end
  status.addEphemeralEffect("stun", C.stun.duration, ctx.sourceId)
end

function PROCS.entangle(ctx, result)
  if ctx.boss or not reTarget.cooldown("cook_entangle", C.entangle.cooldown) then return end
  status.addEphemeralEffect("cook_root", C.entangle.duration, ctx.sourceId)
end

function PROCS.poison(ctx, result)
  local list = scratch(ctx, "cookPoison")
  local t = now()
  local alive = {}
  for _, untilT in ipairs(list) do if untilT > t then alive[#alive + 1] = untilT end end
  if #alive >= C.poison.max then
    ctx.state.cookPoison = alive
    return
  end
  alive[#alive + 1] = t + C.poison.duration
  ctx.state.cookPoison = alive
  dot(ctx, result, C.poison, "cook_poison")
end

function PROCS.bleed(ctx, result)
  dot(ctx, result, C.bleed, "cook_bleed")
end

function PROCS.radiate(ctx, result)
  dot(ctx, result, C.radiate, "cook_radiate")
  stack(ctx, result, "cook_radiate", 1, C.radiate.duration, { reDamageTaken = C.radiate.taken })
end

function PROCS.mark(ctx, result)
  stack(ctx, result, "cook_mark", C.mark.max, C.mark.duration, { reDamageTaken = C.mark.perStack })
  status.addEphemeralEffect("re_trait_mark", C.mark.duration, ctx.sourceId)
end

function PROCS.corrode(ctx, result)
  stack(ctx, result, "cook_corrode", 1, C.corrode.duration, { reDamageTaken = C.corrode.taken })
end

function PROCS.blind(ctx, result)
  if ctx.boss then return end
  status.addEphemeralEffect("cook_blind", C.blind.duration, ctx.sourceId)
end

cookTarget.PROCS = PROCS
-- the order procs are rolled in (deterministic for tests)
cookTarget.ORDER = { "burn", "chill", "freeze", "poison", "bleed", "mark", "fear", "stun", "radiate", "corrode",
                     "entangle", "blind", "sticky" }

reTarget.effect("cook_proc", function(e, ctx, result)
  if e.crit then
    for _, n in ipairs(result.notifications or {}) do
      local ht = type(n.hitType) == "string" and n.hitType:lower() or ""
      if ht ~= "kill" and ht ~= "shieldhit" then n.hitType = "stronghit" end
    end
  end
  if result.killed or ctx.targetType == "other" then return end
  if result.damage <= 0 then return end
  local p = e.p
  if type(p) ~= "table" then return end
  for _, key in ipairs(cookTarget.ORDER) do
    local chance = p[key]
    if chance and chance > 0 and math.random() < chance then
      local fn = PROCS[key]
      local ok, err = pcall(fn, ctx, result)
      if not ok then re.logOnce("cookproc:" .. key .. tostring(err), "cook proc %s failed: %s", key, tostring(err)) end
    end
  end
end)
