-- Shared helpers of the arsenal sandbox panes and host script (client side: needs `player`,
-- `status`, `world`, `root`). Everything that touches the re-combat framework is guarded:
-- with the phase-2 content missing the panes show empty lists instead of erroring.
--
-- The "lab" status effect (/stats/effects/sandbox/arsenallab) is the only script context that
-- has the player's mcontroller, so everything that needs it goes through status properties:
--   sandboxArsenal.move       { overrides }   movement parameter overrides (movement pane)
--   sandboxArsenal.flags      { infiniteEnergy, infiniteAmmo }
--   sandboxArsenal.teleport   { position = {x, y}, seq = n }
--   sandboxArsenal.telemetry  written by the effect every tick (movement HUD)

arsenal = arsenal or {}

arsenal.LAYOUT = "/dungeons/sandbox/arsenal/sandbox_arsenal_layout.json"
arsenal.UI = "/debugscenarios/arsenal/ui/"
arsenal.EFFECT = "sandboxarsenallab"
arsenal.EFFECT_CATEGORY = "sandboxarsenal"
arsenal.GOD_CATEGORY = "sandboxarsenalgod"

function arsenal.try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

local layoutCache
function arsenal.layout()
  if layoutCache == nil then
    local ok, json = pcall(root.assetJson, arsenal.LAYOUT)
    layoutCache = ok and type(json) == "table" and json or false
  end
  return layoutCache or {}
end

-- ------------------------------------------------------------------ lab effect / properties

function arsenal.ensureLab()
  local list = arsenal.try(status.getPersistentEffects, arsenal.EFFECT_CATEGORY) or {}
  for _, e in ipairs(list) do
    if e == arsenal.EFFECT then return true end
  end
  return pcall(status.setPersistentEffects, arsenal.EFFECT_CATEGORY, { arsenal.EFFECT })
end

function arsenal.get(key, default)
  local v = arsenal.try(status.statusProperty, "sandboxArsenal." .. key)
  if v == nil then return default end
  return v
end

function arsenal.set(key, value)
  pcall(status.setStatusProperty, "sandboxArsenal." .. key, value)
end

function arsenal.flags()
  local f = arsenal.get("flags")
  return type(f) == "table" and f or {}
end

function arsenal.setFlag(name, value)
  local f = arsenal.flags()
  local out = { infiniteEnergy = f.infiniteEnergy == true, infiniteAmmo = f.infiniteAmmo == true }
  out[name] = value and true or false
  arsenal.set("flags", out)
  arsenal.ensureLab()
end

local teleportSeq = 0
function arsenal.teleport(position)
  arsenal.ensureLab()
  teleportSeq = math.max(teleportSeq, (type(arsenal.get("teleport")) == "table" and arsenal.get("teleport").seq or 0)) + 1
  arsenal.set("teleport", { position = { position[1], position[2] }, seq = teleportSeq })
end

function arsenal.godMode()
  local list = arsenal.try(status.getPersistentEffects, arsenal.GOD_CATEGORY) or {}
  return #list > 0
end

function arsenal.setGodMode(on)
  if on then
    pcall(status.setPersistentEffects, arsenal.GOD_CATEGORY, { { stat = "invulnerable", amount = 1 } })
  else
    pcall(status.clearPersistentEffects, arsenal.GOD_CATEGORY)
  end
end

-- ------------------------------------------------------------------ pane lifecycle
--
-- Panes opened by interacting with an object are bound to it: the engine closes them when the
-- player walks out of reach, and opening another pane from the same object replaces them.
-- Consoles that must stay open while moving (movement tuner, weapon console, readouts)
-- therefore reopen themselves "detached" (no source entity). Open panes are tracked in the
-- scenario data store (when the scenario framework is there) so hotkeys can toggle them.
--
--   function init()   ... arsenal.paneInit("movement", true) end       -- true = detach
--   function update() if arsenal.paneUpdate("movement") then return end ... end
--   function uninit() arsenal.paneUninit("movement") end

local function data(key, value, write)
  if type(scenario) ~= "table" then return nil end
  if write then
    pcall(scenario.setData, key, value)
    return nil
  end
  local ok, v = pcall(scenario.getData, key)
  return ok and v or nil
end

function arsenal.openPane(name)
  return pcall(player.interact, "ScriptPane", arsenal.UI .. name .. ".config")
end

function arsenal.isOpen(name)
  return data("arsenal.open." .. name) == true
end

-- opens the pane, or closes it when it is already open (needs the scenario data store)
function arsenal.togglePane(name)
  if arsenal.isOpen(name) then
    data("arsenal.close." .. name, true, true)
  else
    arsenal.openPane(name)
  end
end

local paneState = {}
function arsenal.paneInit(name, detach)
  local st = { detach = false }
  paneState[name] = st
  local source = arsenal.try(pane.sourceEntity)
  if detach and source and source ~= 0 then
    st.detach = true          -- handled in the first update (not during init)
    return
  end
  data("arsenal.close." .. name, nil, true)
  data("arsenal.open." .. name, true, true)
  st.registered = true
end

-- true = the pane is going away this frame: skip the rest of update
function arsenal.paneUpdate(name)
  local st = paneState[name]
  if not st then return false end
  if st.gone then return true end
  if st.detach then
    st.gone = true
    if arsenal.isOpen(name) then
      data("arsenal.close." .. name, true, true)      -- interacting again closes the open one
    else
      arsenal.openPane(name)
    end
    pane.dismiss()
    return true
  end
  if data("arsenal.close." .. name) == true then
    st.gone = true
    data("arsenal.close." .. name, nil, true)
    pane.dismiss()
    return true
  end
  return false
end

function arsenal.paneUninit(name)
  local st = paneState[name]
  if st and st.registered then
    data("arsenal.open." .. name, nil, true)
  end
end

function arsenal.message(text)
  if type(interface) == "table" and interface.queueMessage then
    pcall(interface.queueMessage, text)
  end
end

-- ------------------------------------------------------------------ re-combat access

local traitsLoaded
-- the reTraits table, or nil when the framework is not installed
function arsenal.reTraits()
  if traitsLoaded == nil then
    traitsLoaded = pcall(require, "/scripts/re/traits.lua") and type(reTraits) == "table"
  end
  return traitsLoaded and reTraits or nil
end

local RARITY_ORDER = { common = 1, uncommon = 2, rare = 3, legendary = 4 }
arsenal.RARITIES = { "common", "uncommon", "rare", "legendary" }
arsenal.CATEGORIES = { "melee", "staff", "gun" }
arsenal.SOURCES = { "bound", "random", "inherent" }

-- Every registered trait as a list of defs sorted by rarity then name ({} without framework).
function arsenal.traitList()
  local T = arsenal.reTraits()
  if not T then return {} end
  local ok, registry = pcall(T.registry)
  if not ok or type(registry) ~= "table" then return {} end
  local list = {}
  for _, def in pairs(registry) do list[#list + 1] = def end
  table.sort(list, function(a, b)
    local ra, rb = RARITY_ORDER[a.rarity] or 9, RARITY_ORDER[b.rarity] or 9
    if ra ~= rb then return ra < rb end
    local na, nb = tostring(a.name or a.id):lower(), tostring(b.name or b.id):lower()
    if na ~= nb then return na < nb end
    return tostring(a.id) < tostring(b.id)
  end)
  return list
end

function arsenal.traitDef(id)
  local T = arsenal.reTraits()
  if not T then return nil end
  local ok, def = pcall(T.get, id)
  return ok and def or nil
end

function arsenal.rarityColor(rarity)
  local T = arsenal.reTraits()
  local color = T and arsenal.try(T.rarityColor, rarity)
  if type(color) == "string" then return color end
  return ({ common = "#d8d8d8", uncommon = "#5fd35f", rare = "#5aa9ff", legendary = "#ffb23c" })[rarity] or "#d8d8d8"
end

function arsenal.traitHasCategory(def, category)
  if not category or category == "all" then return true end
  for _, c in ipairs(def.categories or arsenal.CATEGORIES) do
    if c == category then return true end
  end
  return false
end

-- case-insensitive plain search in name, id and description
function arsenal.traitMatches(def, needle)
  if not needle or needle == "" then return true end
  needle = needle:lower()
  return tostring(def.name or ""):lower():find(needle, 1, true) ~= nil
    or tostring(def.id or ""):lower():find(needle, 1, true) ~= nil
    or tostring(def.description or ""):lower():find(needle, 1, true) ~= nil
end

function arsenal.statsText(def)
  local parts = {}
  local names = {}
  for k in pairs(def.stats or {}) do names[#names + 1] = k end
  table.sort(names)
  for _, k in ipairs(names) do
    local v = def.stats[k]
    if type(v) == "number" then
      parts[#parts + 1] = string.format("%s %+g", k, v)
    end
  end
  return table.concat(parts, ", ")
end

-- ------------------------------------------------------------------ the held weapon

-- The item in the player's primary hand and where it lives:
--   { slot = <inventory slot or nil>, item = descriptor, config = item config,
--     reWeapon = config.reWeapon or nil, category }
-- or nil when the hand is empty. slot is nil when the item cannot be addressed (then it
-- cannot be rewritten in place).
function arsenal.heldWeapon()
  local item = arsenal.try(player.primaryHandItem)
  if type(item) ~= "table" or not item.name then return nil end
  local held = { item = item }
  local bar = arsenal.try(player.selectedActionBarSlot)
  if type(bar) == "number" then
    local slot = arsenal.try(player.actionBarSlotLink, bar, "primary")
    if slot ~= nil then
      local there = arsenal.try(player.item, slot)
      if type(there) == "table" and there.name == item.name then
        held.slot = slot
        held.item = there
      end
    end
  end
  local cfg = arsenal.try(root.itemConfig, held.item)
  if type(cfg) == "table" then
    held.config = cfg.config
    held.parameters = cfg.parameters
    held.reWeapon = type(cfg.config) == "table" and cfg.config.reWeapon or nil
    held.category = held.reWeapon and held.reWeapon.category or nil
  end
  return held
end

-- Replaces the held item in place with `descriptor` (the build script then refreshes the
-- tooltip; the weapon script re-initialises with the new parameters). Returns ok, reason.
function arsenal.replaceHeld(held, descriptor)
  if not held then return false, "no item in hand" end
  if held.slot == nil then
    return false, "the held item is not in an action bar slot (put it on the bar and select it)"
  end
  local ok, err = pcall(player.setItem, held.slot, descriptor)
  if not ok then return false, tostring(err) end
  return true
end

-- The trait list of a descriptor as stored (parameters.reTraits), falling back to the
-- item's inherent list. Always a fresh array of { id, source }.
function arsenal.itemTraits(held)
  local out = {}
  if not held then return out end
  local list = held.item.parameters and held.item.parameters.reTraits
  if list == nil and held.parameters then list = held.parameters.reTraits end
  if list == nil and held.config then list = held.config.reTraits end
  for _, entry in ipairs(list or {}) do
    if type(entry) == "string" then
      out[#out + 1] = { id = entry, source = "inherent" }
    elseif type(entry) == "table" and entry.id then
      out[#out + 1] = { id = entry.id, source = entry.source or "inherent" }
    end
  end
  return out
end

-- descriptor of `held` with the given trait list / level (nil = keep)
function arsenal.rebuiltDescriptor(held, traits, level)
  local params = {}
  for k, v in pairs(held.item.parameters or {}) do params[k] = v end
  params.tooltipFields = nil
  if traits then
    local arr = jarray()
    for i, t in ipairs(traits) do arr[i] = { id = t.id, source = t.source } end
    params.reTraits = arr
  end
  if level then params.level = level end
  return { name = held.item.name, count = held.item.count or 1, parameters = params }
end

function arsenal.itemLevel(held)
  if not held then return 1 end
  local p = held.item.parameters or {}
  return tonumber(p.level) or tonumber(held.config and held.config.level) or 1
end

-- ------------------------------------------------------------------ entity messages to the held weapon

-- Polls a promise-returning call; use: local p = arsenal.promise(world.sendEntityMessage(...))
-- then p:poll() every frame -> nil while pending, result table { ok = bool, value = ... } once.
function arsenal.promise(rpc)
  local self = { rpc = rpc }
  function self:poll()
    if self.done then return self.done end
    if not self.rpc then
      self.done = { ok = false }
    elseif self.rpc:finished() then
      if self.rpc:succeeded() then
        self.done = { ok = true, value = self.rpc:result() }
      else
        self.done = { ok = false, error = self.rpc:error() }
      end
    end
    return self.done
  end
  return self
end

function arsenal.sendToPlayer(message, ...)
  local ok, rpc = pcall(world.sendEntityMessage, player.id(), message, ...)
  return arsenal.promise(ok and rpc or nil)
end

function arsenal.fmt(v, decimals)
  if type(v) ~= "number" then return "-" end
  return string.format("%." .. (decimals or 1) .. "f", v)
end
