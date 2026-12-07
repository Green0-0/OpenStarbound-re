-- re-weapon ability modules. An ability is a plain table registered with
--   ReAbility.define("typename", { run = function(self, atk) ... end, ... })
-- and configured from the weapon's reWeapon.abilities.<slot>. The core (reweapon.lua)
-- instantiates one per slot and drives it. API reference: doc/combat/framework.md.

require "/scripts/re/util.lua"

ReAbility = ReAbility or {}
ReAbility.types = ReAbility.types or {}

local Base = {}
Base.__index = Base
ReAbility.Base = Base

-- Registers an ability type. Methods not defined fall back to ReAbility.Base.
function ReAbility.define(typeName, def)
  def.__index = def
  def.typeName = typeName
  setmetatable(def, Base)
  ReAbility.types[typeName] = def
  return def
end

local function basename(path)
  return (string.match(path, "([^/]+)%.lua$"))
end

-- cfg: the JSON of reWeapon.abilities.<slot> ({ script = "/path/x.lua", type = "x"?, ... }).
function ReAbility.instantiate(weapon, slot, cfg)
  if type(cfg) ~= "table" or type(cfg.script) ~= "string" then
    re.logOnce("ability:" .. slot, "ability slot %s has no script", slot)
    return nil
  end
  if not re.try("ability script " .. cfg.script, require, cfg.script) then return nil end
  local typeName = cfg.type or basename(cfg.script)
  local def = ReAbility.types[typeName]
  if not def then
    re.logOnce("abilitytype:" .. tostring(typeName), "%s did not call ReAbility.define('%s', ...)", cfg.script, tostring(typeName))
    return nil
  end
  return setmetatable({
    weapon = weapon,
    slot = slot,              -- "basic" | "charged" | "secondary"
    config = cfg,
    name = cfg.name or typeName,
    id = typeName,
    stances = cfg.stances or {},
    dt = 0
  }, def)
end

-- ------------------------------------------------------------------ lifecycle (override these)

function Base:init() end                 -- once, after the weapon context is complete
function Base:uninit() end               -- weapon put away
function Base:update(dt) end             -- every tick, active or not
function Base:canStart() return true end -- may this ability start now?
function Base:run(atk) end               -- coroutine body of one use
function Base:interrupt(reason) end      -- run() was aborted ("cancel" | "uninit" | "abort" | "error")

-- Timing / energy bookkeeping of the attack instance about to start.
-- cycleTime: base seconds this use occupies (charged abilities: WITHOUT the charge time,
-- the core adds it); hitSlots: number of enemy hits that share the energy budget.
function Base:attackInfo()
  return { cycleTime = self.config.cycleTime or 0.5, hitSlots = self.config.hitSlots or 1 }
end

-- ------------------------------------------------------------------ helpers (call from run)

-- Waits `seconds` of attack time (scaled by the attack's timeScale, i.e. attack speed).
-- fn(progress, dt) is called every tick including the first, progress in 0..1.
-- Return true from fn to stop waiting early.
function Base:wait(seconds, fn)
  local atk = self.attack
  local scale = atk and atk.timeScale or 1
  local duration = (seconds or 0) * scale
  local t = 0
  while t < duration do
    if fn and fn(duration > 0 and t / duration or 1, self.dt) then return end
    coroutine.yield()
    t = t + self.dt
  end
  if fn then fn(1, 0) end
end

-- Waits without attack-speed scaling.
function Base:waitReal(seconds, fn)
  local t = 0
  while t < seconds do
    if fn and fn(t / seconds, self.dt) then return end
    coroutine.yield()
    t = t + self.dt
  end
  if fn then fn(1, 0) end
end

-- Yields until fn() is truthy or `timeout` seconds passed. Returns true when fn fired.
function Base:waitUntil(fn, timeout)
  local t = 0
  while true do
    if fn(t, self.dt) then return true end
    if timeout and t >= timeout then return false end
    coroutine.yield()
    t = t + self.dt
  end
end

-- Stance by name (ability stances first, then weapon stances) or a stance table.
function Base:stance(name)
  if type(name) == "table" then return name end
  return self.stances[name] or self.weapon.stances[name]
end

function Base:setStance(name, blend)
  local stance = self:stance(name)
  if stance then
    self.weapon:setStance(stance, blend)
  else
    re.logOnce("stance:" .. self.id .. ":" .. tostring(name), "ability %s: unknown stance %s", self.id, tostring(name))
  end
  return stance
end

-- From here on a buffered input may cut this ability short (true | false | "primary" | "secondary").
function Base:setCancelable(value)
  self.weapon:setCancelable(value == nil and true or value)
end

-- Is the button of this ability's slot held right now?
function Base:held()
  local input = self.weapon.input
  if self.slot == "secondary" then return input.secondary end
  return input.primary
end

function Base:stat(name)
  return self.weapon:stat(name)
end

-- Damage of one hit worth `share` of this attack's cycle (baseDps * cycleTime * share),
-- with level, charge bonus and trait multipliers applied (not the owner's powerMultiplier).
function Base:damage(share)
  return self.weapon:attackDamage(self.attack, { share = share or 1 })
end

-- Damage from a flat level-1 base value (secondaries), same multipliers.
function Base:flatDamage(base)
  return self.weapon:attackDamage(self.attack, { base = base })
end

-- Activates a melee damage area for this tick. See ReWeapon:meleeDamage.
function Base:melee(area, opts)
  return self.weapon:meleeDamage(self.attack, area, opts)
end

-- Spawns projectiles through the pipeline. See reProjectiles.fire.
function Base:fire(spec)
  spec.atk = spec.atk or self.attack
  return reProjectiles.fire(self.weapon, spec)
end

function Base:playSound(name) return self.weapon:playSound(name) end
function Base:setAnimationState(stateType, state, startNew) return self.weapon:setAnimationState(stateType, state, startNew) end
function Base:burstParticles(name) return self.weapon:burstParticles(name) end
