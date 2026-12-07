-- Cooking overhaul: weapon side of the food buffs (system trait "cook_food", every re-weapon).
-- Weapon script context (the holder's master). Reference: doc/cooking-overhaul/runtime.md
-- section "Weapon hooks"; buff numbers: doc/cooking-overhaul/buffs.md.
--
-- Inputs (both written by the queue, /scripts/cook/queue.lua, on the holder):
--   status stats reFood_<stat>       bonuses in re trait-stat units (0.3 = +30%, pierce 1 = +1)
--   status property cookTotals       { buffId = effective total } (share, effectiveness, modes,
--                                     hard caps already applied). Hook name == buff id.
-- Holders without food (NPCs, players with an empty gauge) cost one property read per
-- pollInterval and nothing else.
--
-- Where each family runs:
--   bridge (reFood_*)            modifyStats (added to the aggregated trait stats)
--   off_critchance / critdmg     rolled once per attack (computeDamage / sourceData), crit hits
--                                show the vanilla "stronghit" number and hit effect
--   off_el_<element>, sit_* that only depend on the holder        computeDamage
--   off_anti_<element>, sit_* that depend on the target           sourceData target entry "cook_target"
--   proc_* applied on the target (burn, chill, freeze, poison...) sourceData onHit entry "cook_proc"
--   proc_* spawned by the weapon (shock, chain, cosmic), proc_lifeleech, proc_energyleech,
--   sus_onhit, shd_onhit                                            hitDealt
--   sus_onkill, shd_onkill, en_onkill, mob_postkill, sit_momentum   kill

require "/scripts/re/util.lua"
require "/re/traits/shield.lua"

cookWeapon = cookWeapon or {}

local TARGET_SCRIPT = "/scripts/cook/foodweapon.target.lua"
local ELEMENTS = { "physical", "fire", "ice", "electric", "poison", "shadow", "cosmic", "radioactive" }

-- buff id -> short key of the onHit "cook_proc" entry (target-side procs, chance in pp)
local TARGET_PROCS = {
  proc_burn = "burn", proc_chill = "chill", proc_freeze = "freeze", proc_poison = "poison",
  proc_bleed = "bleed", proc_mark = "mark", proc_fear = "fear", proc_stun = "stun",
  proc_radiate = "radiate", proc_corrode = "corrode", proc_entangle = "entangle",
  proc_blind = "blind", proc_sticky = "sticky"
}
-- buff id -> key of the "cook_target" entry (target-side situational damage, value in %)
local TARGET_SITS = {
  sit_creatures = "c", sit_npcs = "n", sit_bosses = "b", sit_fresh_target = "fr", sit_execute = "ex",
  sit_close = "cl", sit_far = "fa", sit_firsthit = "fh", sit_ramp = "rp", sit_debuffed = "db"
}
cookWeapon.TARGET_PROCS, cookWeapon.TARGET_SITS = TARGET_PROCS, TARGET_SITS

local function num(v) return type(v) == "number" and v or 0 end

-- ------------------------------------------------------------------ inputs

-- cookTotals of the holder (cached; refreshed by update every pollInterval).
function cookWeapon.totals(self)
  return self.state.totals or {}
end

function cookWeapon.readTotals(self)
  local ok, t = pcall(status.statusProperty, "cookTotals", nil)
  if not ok or type(t) ~= "table" then t = {} end
  self.state.totals = t
  self.state.any = next(t) ~= nil
  return t
end

-- reFood_<stat> for every re stat of /re/combat.config "stats" (minus bridgeSkip).
function cookWeapon.bridge(self, w)
  local out, skip = {}, {}
  for _, name in ipairs(self.config.bridgeSkip or {}) do skip[name] = true end
  for name in pairs((w and w.combat or re.config()).stats or {}) do
    if not skip[name] then
      local ok, v = pcall(status.stat, "reFood_" .. name)
      if ok and type(v) == "number" and v ~= 0 then out[name] = v end
    end
  end
  return out
end

local function bridgeKey(b)
  local names = {}
  for k in pairs(b) do names[#names + 1] = k end
  table.sort(names)
  local parts = {}
  for _, k in ipairs(names) do parts[#parts + 1] = k .. "=" .. string.format("%.4f", b[k]) end
  return table.concat(parts, ";")
end

-- ------------------------------------------------------------------ holder conditions

local function onGround() return mcontroller.onGround() end
local function inLiquid(c) return (mcontroller.liquidPercentage() or 0) >= (c.liquidPercentage or 0.3) end

-- Enemies near the holder, cached for queryCache seconds (computeDamage may run often).
local function nearbyEnemies(self, w, radius, max)
  local cache = self.state.query
  local key = radius .. ":" .. (max or 0)
  local now = w.time
  if cache and cache.time and now - cache.time < (self.config.queryCache or 0.25) and cache[key] then return cache[key] end
  if not cache or not cache.time or now - cache.time >= (self.config.queryCache or 0.25) then
    cache = { time = now }
    self.state.query = cache
  end
  local list = re.findEnemies(w.ownerId, mcontroller.position(), radius, { max = max })
  cache[key] = #list
  return #list
end

local function isDay()
  local pos = mcontroller.position()
  local okT, terrestrial = pcall(world.terrestrial)
  if not okT or not terrestrial then return false end
  local okU, under = pcall(world.underground, pos)
  if okU and under then return false end
  local okD, tod = pcall(world.timeOfDay)
  return okD and type(tod) == "number" and tod < 0.5
end

local function isNight()
  local pos = mcontroller.position()
  local okU, under = pcall(world.underground, pos)
  if okU and under then return true end
  local okT, terrestrial = pcall(world.terrestrial)
  if not okT or not terrestrial then return false end
  local okD, tod = pcall(world.timeOfDay)
  return okD and type(tod) == "number" and tod >= 0.5
end

local function nonEmpty(list)
  if type(list) ~= "table" then return false end
  for _, v in pairs(list) do
    if v ~= nil and v ~= "" then return true end
  end
  return false
end

local function inHazard()
  local pos = mcontroller.position()
  local ok, env = pcall(world.environmentStatusEffects, pos)
  if ok and nonEmpty(env) then return true end
  local okW, weather = pcall(world.weatherStatusEffects, pos)
  return okW and nonEmpty(weather)
end

-- Kills of the holder in the last `window` seconds, for sit_momentum. Kept in the status
-- property cookKills = { world = <world id>, times = { world.time() ... } } so it survives
-- weapon swaps. World clocks differ between worlds (and a property outlives the session), so
-- the list is only valid on the world that wrote it and only times with 0 <= now - t <= window
-- count; anything else is dropped (and the property cleared) on the next read.
local KILLS = "cookKills"
local worldKey

function cookWeapon.worldKey()
  if worldKey then return worldKey end
  local ok, tag = pcall(world.cookWorld)
  if ok and type(tag) == "table" and type(tag.id) == "string" and tag.id ~= "" then
    worldKey = tag.id
  else
    local okT, wt = pcall(world.type)
    worldKey = "type:" .. tostring(okT and wt or "?")
  end
  return worldKey
end

-- The valid recent kill times (oldest first); clears a stale / foreign property.
function cookWeapon.killTimes(window)
  local p = status.statusProperty(KILLS, nil)
  if type(p) ~= "table" then return {} end
  local now = world.time()
  local out, stale = {}, false
  if p.world ~= cookWeapon.worldKey() or type(p.times) ~= "table" then
    stale = true
  else
    for _, t in ipairs(p.times) do
      local age = type(t) == "number" and now - t or -1
      if age >= 0 and age <= window then out[#out + 1] = t else stale = true end
    end
  end
  if stale then
    if #out == 0 then status.setStatusProperty(KILLS, nil)
    else status.setStatusProperty(KILLS, { world = cookWeapon.worldKey(), times = out }) end
  end
  return out
end

function cookWeapon.recentKills(window)
  return #cookWeapon.killTimes(window)
end

function cookWeapon.addKill(window, max)
  local out = cookWeapon.killTimes(window)
  out[#out + 1] = world.time()
  while #out > max do table.remove(out, 1) end
  status.setStatusProperty(KILLS, { world = cookWeapon.worldKey(), times = out })
end

-- Sum of every holder-side damage bonus for this attack (fractions). Additive with each
-- other (one "food" layer), multiplied with everything else.
function cookWeapon.holderBonus(self, w, atk)
  local t, c = self.state.totals or {}, self.config
  local bonus = 0
  local el = t["off_el_" .. tostring(atk.element or w.element)]
  if el then bonus = bonus + el / 100 end

  local v = t.sit_fullhp_self
  if v and status.resourcePercentage("health") >= (c.fullHp or 0.999) then bonus = bonus + v / 100 end
  v = t.sit_lowhp_self
  if v and status.resourcePercentage("health") < (c.lowHp or 0.3) then bonus = bonus + v / 100 end
  v = t.sit_airborne
  if v and not onGround() and not inLiquid(c) then bonus = bonus + v / 100 end
  v = t.sit_grounded
  if v and onGround() then bonus = bonus + v / 100 end
  v = t.sit_still
  if v and (self.state.stillTime or 0) >= (c.stillTime or 0.5) then bonus = bonus + v / 100 end
  v = t.sit_moving
  if v and onGround() and math.abs(mcontroller.velocity()[1]) >= (c.movingSpeed or 4) then bonus = bonus + v / 100 end
  v = t.sit_night
  if v and isNight() then bonus = bonus + v / 100 end
  v = t.sit_day
  if v and isDay() then bonus = bonus + v / 100 end
  v = t.sit_liquid
  if v and inLiquid(c) then bonus = bonus + v / 100 end
  v = t.sit_crowd
  if v then
    local n = nearbyEnemies(self, w, c.crowdRadius or 8, c.crowdMax or 5)
    bonus = bonus + v / 100 * math.min(n, c.crowdMax or 5)
  end
  v = t.sit_alone
  if v and nearbyEnemies(self, w, c.aloneRadius or 12, 2) <= 1 then bonus = bonus + v / 100 end
  v = t.sit_momentum
  if v then
    bonus = bonus + v / 100 * math.min(cookWeapon.recentKills(c.momentumWindow or 10), c.momentumMax or 5)
  end
  v = t.sit_fullenergy or t.en_overclock
  if v and w:energyFraction() > (c.fullEnergy or 0.8) then bonus = bonus + v / 100 end
  v = t.sit_hazard
  if v and inHazard() then bonus = bonus + v / 100 end
  v = t.sit_shielded
  if v and status.isResource("damageAbsorption") and status.resource("damageAbsorption") > 0 then bonus = bonus + v / 100 end
  return bonus
end

-- One crit roll per attack instance (all its hits crit or none). Trait attacks never crit.
function cookWeapon.crit(self, atk)
  if atk.kind == "trait" then return false end
  local data = atk.data or {}
  atk.data = data
  if data.cookCrit == nil then
    local chance = num((self.state.totals or {}).off_critchance) / 100
    data.cookCrit = chance > 0 and math.random() < chance
  end
  return data.cookCrit
end

function cookWeapon.critMultiplier(self)
  return math.max(1, (self.config.critBase or 1.5) + num((self.state.totals or {}).off_critdmg) / 100)
end

-- ------------------------------------------------------------------ sourceData entries

-- The "cook_target" and "cook_proc" payloads for this attack (nil when empty).
function cookWeapon.entries(self, atk)
  local t = self.state.totals or {}
  local target, any = { type = "cook_target", script = TARGET_SCRIPT, trait = "cook_food" }, false
  for id, key in pairs(TARGET_SITS) do
    local v = t[id]
    if v and v ~= 0 then target[key] = v / 100 any = true end
  end
  local anti
  for _, el in ipairs(ELEMENTS) do
    local v = t["off_anti_" .. el]
    if v and v ~= 0 then
      anti = anti or {}
      anti[el] = v / 100
    end
  end
  if anti then target.an = anti any = true end
  local crit = cookWeapon.crit(self, atk)
  if crit then target.crit = true any = true end

  local procs, anyProc = {}, false
  for id, key in pairs(TARGET_PROCS) do
    local v = t[id]
    if v and v > 0 then procs[key] = math.min(1, v / 100) anyProc = true end
  end
  local proc
  if anyProc or crit then
    proc = { type = "cook_proc", script = TARGET_SCRIPT, trait = "cook_food", p = procs, crit = crit or nil }
  end
  return any and target or nil, proc
end

-- ------------------------------------------------------------------ weapon-side procs

-- A bookkeeping attack for the weapon's own procs (one per source attack; does not replace
-- the weapon's lastAttack / attackCount, like re_blast_hit).
local function procAttack(w, atk, key, name, element)
  local data = atk.data or {}
  atk.data = data
  local a = data[key]
  if not a then
    local last, count = w.lastAttack, w.attackCount
    a = w:newFreeAttack({ name = name, element = element or atk.element })
    w.lastAttack, w.attackCount = last, count
    data[key] = a
  end
  return a
end

local function power()
  local ok, p = pcall(activeItem.ownerPowerMultiplier)
  if not ok or type(p) ~= "number" or p <= 0 then return 1 end
  return p
end

-- Fires a noProc hit at `targetId` only (never anyone else).
function cookWeapon.targetedStrike(w, atk, targetId, damage, spec, tag, element)
  local pos = world.entityPosition(targetId)
  if not pos then return nil end
  local params = { speed = 0 }
  if spec.processing then params.processing = spec.processing end
  return reProjectiles.fire(w, {
    type = spec.projectile or "re_strike",
    position = pos,
    aimVector = {1, 0},
    damage = damage,
    atk = procAttack(w, atk, "cook_" .. tag, tag, element),
    scale = spec.radius or 1,
    applyStats = false,
    noHooks = true,
    sourceData = { noProc = true, only = targetId, tag = "cook_" .. tag },
    params = params
  })
end

local function roll(v) return v and v > 0 and math.random() < v / 100 end

function cookWeapon.weaponProcs(self, w, hit, atk)
  local t, c = self.state.totals, self.config
  local base = hit.damage / power()
  -- shock: arcs to 1 other enemy for 40% of the hit
  if roll(t.proc_shock) then
    local pos = world.entityExists(hit.targetId) and world.entityPosition(hit.targetId) or hit.position
    local other = pos and re.nearestEnemy(w.ownerId, pos, c.shock.range or 8, { exclude = hit.targetId, lineOfSight = true })
    if other then cookWeapon.targetedStrike(w, atk, other, base * (c.shock.fraction or 0.4), c.shock, "shock", "electric") end
  end
  -- chain: the hit jumps to 1 nearby enemy at 50%
  if roll(t.proc_chain) then
    local pos = world.entityExists(hit.targetId) and world.entityPosition(hit.targetId) or hit.position
    local other = pos and re.nearestEnemy(w.ownerId, pos, c.chain.range or 8, { exclude = hit.targetId, lineOfSight = true })
    if other then cookWeapon.targetedStrike(w, atk, other, base * (c.chain.fraction or 0.5), c.chain, "chain") end
  end
  -- starfall: a cosmic bolt hits the same target for 60%
  if roll(t.proc_cosmic) and not hit.killed and world.entityExists(hit.targetId) then
    cookWeapon.targetedStrike(w, atk, hit.targetId, base * (c.cosmic.fraction or 0.6), c.cosmic, "cosmic", "cosmic")
  end
  -- siphon: chance for weapon energy
  if roll(t.proc_energyleech) then w:addEnergy(c.energyLeech or 3, "cook") end
end

-- ------------------------------------------------------------------ the trait

local hooks = {}

function hooks.init(self, w)
  local st = self.state
  st.pollTimer = 0
  st.stillTime = 0
  st.susReadyAt, st.shdReadyAt = 0, 0
  st.bridge, st.bridgeKey = {}, ""
  -- energy / ammo above the BASE max were clamped by the core's first (hook-less) stat
  -- refresh; restore them once the food bonus to energyMax / ammoMax is in
  st.restoreEnergy = config.getParameter("reEnergy")
  st.restoreAmmo = config.getParameter("reAmmo")
  cookWeapon.readTotals(self)
  -- drop sit_momentum kills left from another world / an earlier session
  pcall(cookWeapon.killTimes, self.config.momentumWindow or 10)
  st.bridge = cookWeapon.bridge(self, w)
  st.bridgeKey = bridgeKey(st.bridge)
end

function hooks.modifyStats(self, w, stats)
  local b = self.state.bridge
  if not b then return end
  for name, v in pairs(b) do
    if reTraits.statType(name) == "mult" then
      stats[name] = math.max(0, (stats[name] or 1) + v)
    else
      stats[name] = (stats[name] or 0) + v
    end
  end
end

function hooks.update(self, w, dt)
  local st, c = self.state, self.config
  if st.restoreEnergy or st.restoreAmmo then
    if type(st.restoreEnergy) == "number" and st.restoreEnergy > w.energy then
      w:setEnergy(math.min(st.restoreEnergy, w.energyMax), "cook")
    end
    if type(st.restoreAmmo) == "number" and st.restoreAmmo > w.ammo then
      w:setAmmo(math.min(st.restoreAmmo, w.ammoMax), "cook")
    end
    st.restoreEnergy, st.restoreAmmo = nil, nil
  end

  -- standing still (sit_still): on the ground, hardly moving
  if onGround() and math.abs(mcontroller.velocity()[1]) < (c.stillSpeed or 0.5) then
    st.stillTime = st.stillTime + dt
  else
    st.stillTime = 0
  end

  st.pollTimer = st.pollTimer - dt
  if st.pollTimer > 0 then return end
  st.pollTimer = c.pollInterval or 0.25
  cookWeapon.readTotals(self)
  local b = cookWeapon.bridge(self, w)
  local k = bridgeKey(b)
  if k ~= st.bridgeKey then
    st.bridge, st.bridgeKey = b, k
    w:refreshStats()
  end
end

function hooks.computeDamage(self, w, d)
  if not self.state.any then return end
  local atk = d.atk
  if atk.kind == "trait" then return end
  local bonus = cookWeapon.holderBonus(self, w, atk)
  local m = math.max(0, 1 + bonus)
  if cookWeapon.crit(self, atk) then m = m * cookWeapon.critMultiplier(self) end
  d.multiplier = d.multiplier * m
end

function hooks.sourceData(self, w, sd, atk)
  if not self.state.any or sd.noProc or atk.kind == "trait" then return end
  local target, proc = cookWeapon.entries(self, atk)
  if target then
    sd.target = sd.target or {}
    sd.target[#sd.target + 1] = target
  end
  if proc then
    sd.onHit = sd.onHit or {}
    sd.onHit[#sd.onHit + 1] = proc
  end
end

function hooks.hitDealt(self, w, hit, atk)
  local st, t, c = self.state, self.state.totals, self.config
  if not st.any or hit.negated or hit.targetType == "other" then return end

  -- leech: % of the health every hit removes (DOT and proc hits count, like leech_life)
  local leech = num(t.proc_lifeleech)
  if leech > 0 then
    local dealt = hit.healthLost
    if not dealt or dealt <= 0 then dealt = hit.killed and math.min(hit.damage, hit.healthBefore or hit.damage) or 0 end
    if dealt > 0 then status.modifyResource("health", dealt * leech / 100) end
  end

  if hit.noProc or (hit.damage <= 0 and not hit.killed) then return end

  local v = num(t.sus_onhit)
  if v > 0 and w.time >= st.susReadyAt then
    st.susReadyAt = w.time + (c.susOnHitCooldown or 0.5)
    status.modifyResourcePercentage("health", v / 100)
  end
  v = num(t.shd_onhit)
  if v > 0 and w.time >= st.shdReadyAt then
    st.shdReadyAt = w.time + (c.shdOnHitCooldown or 1)
    reShield.grant(v / 100, c.shdOnHitCap or 0.2)
  end

  if hit.damage > 0 then cookWeapon.weaponProcs(self, w, hit, atk) end
end

function hooks.kill(self, w, hit, atk)
  local st, t, c = self.state, self.state.totals, self.config
  if not st.any or hit.targetType == "other" then return end
  local v = num(t.sus_onkill)
  if v > 0 then status.modifyResourcePercentage("health", v / 100) end
  v = num(t.shd_onkill)
  if v > 0 then reShield.grant(v / 100, c.shdOnKillCap or 0.5) end
  v = num(t.en_onkill)
  if v > 0 then w:addEnergy(v, "cook") end
  v = num(t.mob_postkill)
  if v ~= 0 then
    status.setStatusProperty("cookPostKillSpeed", v / 100)
    status.addEphemeralEffect("cook_postkill", c.postKillTime or 3)
  end
  if t.sit_momentum then cookWeapon.addKill(c.momentumWindow or 10, c.momentumMax or 5) end
end

reTraits.define("cook_food", hooks)
