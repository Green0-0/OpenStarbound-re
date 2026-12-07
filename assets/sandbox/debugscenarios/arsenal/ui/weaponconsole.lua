-- Weapon debug console of the arsenal sandbox (console object in the hub, F5).
--
-- Works on the re-weapon in the player's primary hand through the core's entity messages:
--   re.weaponState  -> live state (polled 10x per second)
--   re.refill(energy?, ammo?)
-- Infinite energy / ammo are flags read by the lab status effect, so they keep working with
-- this pane closed. Level changes and "Reset weapon" rewrite the item in its inventory slot.
-- God mode is the persistent stat "invulnerable" (category sandboxarsenalgod).
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

local state          -- last re.weaponState answer
local stateAge = 99
local pending
local pollTimer = 0
local held
local heldTimer = 0
local note, noteTimer = "", 0

local function say(text) note, noteTimer = text, 3 end

function init()
  ui.init("canvas")
  arsenal.paneInit("weaponconsole", true)
  arsenal.ensureLab()
  held = arsenal.heldWeapon()
end

function uninit()
  arsenal.paneUninit("weaponconsole")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

local function refill(energy, ammo)
  -- nil = max (core default); to leave one gauge alone pass its current value
  if not state then return end
  pcall(world.sendEntityMessage, player.id(), "re.refill", energy, ammo)
end

local function poll(dt)
  stateAge = stateAge + dt
  if pending then
    local r = pending:poll()
    if r then
      pending = nil
      if r.ok and type(r.value) == "table" then
        state, stateAge = r.value, 0
      end
    end
  else
    pollTimer = pollTimer - dt
    if pollTimer <= 0 then
      pollTimer = 0.1
      pending = arsenal.sendToPlayer("re.weaponState")
    end
  end
  if stateAge > 0.6 then state = nil end      -- no held re-weapon answers
  heldTimer = heldTimer - dt
  if heldTimer <= 0 then
    heldTimer = 0.25
    held = arsenal.heldWeapon()
  end
end

local function bar(x, y, w, label, value, max, color)
  ui.text(x, y, label)
  ui.rect(x + 38, y, w - 100, 7, ui.colors.track)
  if type(value) == "number" and type(max) == "number" and max > 0 then
    ui.rect(x + 38, y, math.floor((w - 100) * math.max(0, math.min(1, value / max))), 7, color)
    ui.text(x + w, y, string.format("%.1f / %.0f", value, max), { align = "right" })
  else
    ui.text(x + w, y, "-", { align = "right", color = ui.colors.dim })
  end
end

local function setLevel(level)
  if not held or not held.reWeapon then return end
  level = math.max(1, math.min(10, level))
  local ok, err = arsenal.replaceHeld(held, arsenal.rebuiltDescriptor(held, nil, level))
  say(ok and ("weapon level " .. level) or ("cannot set the level: " .. tostring(err)))
  heldTimer = 0
end

local function resetAll()
  arsenal.set("flags", { infiniteEnergy = false, infiniteAmmo = false })
  arsenal.setGodMode(false)
  pcall(status.setResourcePercentage, "health", 1)
  if held and held.reWeapon then
    local ok, err = arsenal.replaceHeld(held, { name = held.item.name, count = 1, parameters = jobject() })
    say(ok and "weapon rebuilt from its item config, flags off, healed" or ("flags off; weapon not reset: " .. tostring(err)))
  else
    say("flags off, healed")
  end
  heldTimer = 0
end

local function statLines()
  local T = arsenal.reTraits()
  if not T or not state or type(state.traits) ~= "table" then return {} end
  local tables = {}
  for _, id in ipairs(state.traits) do
    local def = arsenal.traitDef(id)
    if def and type(def.stats) == "table" then tables[#tables + 1] = def.stats end
  end
  local stats = arsenal.try(T.aggregateStats, tables)
  if type(stats) ~= "table" then return {} end
  local names = {}
  for k, v in pairs(stats) do
    if type(v) == "number" then
      local kind = arsenal.try(T.statType, k)
      local neutral = (kind == "mult") and 1 or 0
      if math.abs(v - neutral) > 1e-6 then names[#names + 1] = k end
    end
  end
  table.sort(names)
  local out = {}
  for _, k in ipairs(names) do
    local kind = arsenal.try(T.statType, k)
    out[#out + 1] = kind == "mult" and string.format("%s x%.2f", k, stats[k]) or string.format("%s %+g", k, stats[k])
  end
  return out
end

function update(dt)
  if arsenal.paneUpdate("weaponconsole") then return end
  poll(dt)
  noteTimer = math.max(0, noteTimer - dt)

  ui.begin()
  local w, h = ui.size()
  local flags = arsenal.flags()
  local y = 5

  -- identity
  if held then
    local name = held.config and held.config.shortdescription or held.item.name
    ui.text(6, y, tostring(name) .. "  ^#9aa4b8;" .. tostring(held.item.name), {})
    y = y + 10
    if held.reWeapon then
      ui.text(6, y, string.format("category %s   level %s   state ^#ffd66e;%s^reset;%s", tostring(held.category),
        arsenal.fmt(arsenal.itemLevel(held), 0), state and tostring(state.state) or "-",
        state and state.charge and string.format("   charge %.0f%%", state.charge * 100) or ""))
    else
      ui.text(6, y, "not a re-weapon (no reWeapon config): refill / state / level do not apply", { color = ui.colors.warn })
    end
  else
    ui.text(6, y, "Hold a re-weapon in the primary hand.", { color = ui.colors.warn })
    y = y + 10
  end
  y = y + 12

  -- gauges
  bar(6, y, w - 12, "energy", state and state.energy, state and state.energyMax, ui.colors.accent)
  y = y + 10
  if state and (state.ammoMax or 0) > 0 then
    bar(6, y, w - 12, "ammo", state.ammo, state.ammoMax, ui.colors.title)
  else
    ui.text(6, y, "ammo", { color = ui.colors.dim })
    ui.text(w - 6, y, "no ammo gauge", { align = "right", color = ui.colors.dim })
  end
  y = y + 12

  -- actions
  local has = state ~= nil
  if ui.button("refill", 6, y, 56, 12, "Refill all", { enabled = has }) then refill(nil, nil) end
  if ui.button("refillE", 66, y, 56, 12, "Fill energy", { enabled = has }) then refill(nil, state.ammo) end
  if ui.button("refillA", 126, y, 56, 12, "Fill ammo", { enabled = has }) then refill(state.energy, nil) end
  if ui.button("emptyE", 186, y, 52, 12, "Energy 0", { enabled = has }) then refill(0, state.ammo) end
  if ui.button("emptyA", 242, y, 52, 12, "Ammo 0", { enabled = has }) then refill(state.energy, 0) end
  y = y + 17

  if ui.toggle("infE", 6, y, 138, 12, "Infinite energy", flags.infiniteEnergy == true) then
    arsenal.setFlag("infiniteEnergy", not flags.infiniteEnergy)
  end
  if ui.toggle("infA", 156, y, 138, 12, "Infinite ammo", flags.infiniteAmmo == true) then
    arsenal.setFlag("infiniteAmmo", not flags.infiniteAmmo)
  end
  y = y + 15
  local god = arsenal.godMode()
  if ui.toggle("god", 6, y, 138, 12, "God mode (no damage)", god) then arsenal.setGodMode(not god) end
  local level = arsenal.itemLevel(held)
  ui.text(156, y + 2, "Weapon level")
  local delta = ui.stepper("level", 232, y, 62, 12, arsenal.fmt(level, 0))
  if delta ~= 0 then setLevel(math.floor(level + 0.5) + delta) end
  y = y + 15
  if ui.button("heal", 6, y, 56, 12, "Heal me") then pcall(status.setResourcePercentage, "health", 1) end
  if ui.button("reset", 66, y, 116, 12, "Reset weapon + flags") then resetAll() end
  local hp = arsenal.try(status.resource, "health")
  local hpMax = arsenal.try(status.resourceMax, "health")
  if hp and hpMax then
    ui.text(w - 6, y + 2, string.format("health %.0f / %.0f", hp, hpMax), { align = "right", color = ui.colors.dim })
  end
  y = y + 17
  ui.separator(6, y, w - 12)
  y = y + 4

  -- live details
  if state then
    ui.text(6, y, string.format("secondary cost %s   attacks %s   air frozen %s   uid %s", arsenal.fmt(state.secondaryCost, 1),
      tostring(state.attackCount or 0), state.airFrozen and "yes" or "no", tostring(state.uid or "?"):sub(1, 8)), { color = ui.colors.dim })
    y = y + 9
    local a = state.lastAttack
    if type(a) == "table" then
      ui.text(6, y, string.format("last attack #%s  %s / %s   hits %s   last dmg ^#ffd66e;%s^reset;", tostring(a.id), tostring(a.kind),
        tostring(a.ability), tostring(a.hits or 0), arsenal.fmt(a.lastDamage, 1)))
      y = y + 9
      ui.text(6, y, string.format("damage x%s   energy budget %s", arsenal.fmt(a.damageMultiplier, 2), arsenal.fmt(a.energyBudget, 2)), { color = ui.colors.dim })
    else
      ui.text(6, y, "no attack yet", { color = ui.colors.dim })
      y = y + 9
    end
    y = y + 11
    local names = {}
    for _, id in ipairs(state.traits or {}) do
      local def = arsenal.traitDef(id)
      names[#names + 1] = "^" .. arsenal.rarityColor(def and def.rarity or "common") .. ";" .. tostring(def and def.name or id) .. "^reset;"
    end
    ui.text(6, y, "traits: " .. (#names > 0 and table.concat(names, ", ") or "none"), { wrap = w - 12 })
    y = y + 9 * math.max(1, math.ceil(#names / 3))
    local lines = statLines()
    ui.text(6, y, "stats: " .. (#lines > 0 and table.concat(lines, ", ") or "all neutral"), { wrap = w - 12, color = ui.colors.dim })
  elseif held and held.reWeapon then
    ui.text(6, y, "the weapon does not answer re.weaponState (is it in your hands?)", { color = ui.colors.dim })
  end

  if noteTimer > 0 then ui.text(6, h - 11, note, { color = ui.colors.good }) end
  ui.finish()
end
