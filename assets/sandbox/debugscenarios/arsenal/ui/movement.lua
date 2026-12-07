-- Movement tuning pane of the arsenal sandbox (movement console objects, F6).
--
-- Live-overrides the player's movement parameters: every value that differs from its default
-- is written to the status property "sandboxArsenal.move" and applied every tick by the lab
-- status effect with mcontroller.controlParameters (see sandboxarsenallab.lua). Nothing is
-- saved to disk: "Print patch" logs (and copies) a player.config.patch snippet with the
-- current values, to paste into assets/re/player.config.patch.
--
-- Defaults: mcontroller.baseParameters() as published by the lab effect
-- ("sandboxArsenal.base"), else /player.config + /default_actor_movement.config, else the
-- fallback column below. Field meanings: doc/combat/movement.md.
require "/debugscenarios/arsenal/lib/ui.lua"
require "/debugscenarios/arsenal/lib/common.lua"

-- key, group ("" = movementParameters, else the sub-object), min, max, step, fallback, hint
local PARAMS = {
  { "runSpeed", "", 4, 40, 0.5, 14, "target speed while running, tiles/s" },
  { "walkSpeed", "", 2, 20, 0.5, 8, "target speed while walking" },
  { "groundAcceleration", "", 20, 800, 10, 220, "0 -> run speed on the ground, tiles/s^2" },
  { "groundDeceleration", "", 20, 800, 10, 300, "braking on the ground (no input)" },
  { "groundTurnAcceleration", "", 20, 1200, 10, 400, "input against the current velocity" },
  { "airAcceleration", "", 10, 600, 10, 150, "as above, in the air" },
  { "airDeceleration", "", 0, 600, 10, 150, "air braking (0 = keep momentum)" },
  { "airTurnAcceleration", "", 10, 800, 10, 260, "reversal in the air" },
  { "jumpSpeed", "airJumpProfile", 10, 80, 0.5, 42, "jump impulse, tiles/s (height ~ v^2 / 240)" },
  { "jumpReleaseVelocityFactor", "airJumpProfile", 0, 1, 0.05, 0.35, "upward speed kept when jump is released early" },
  { "coyoteTime", "airJumpProfile", 0, 0.5, 0.01, 0.1, "seconds after a ledge a jump still works" },
  { "jumpBufferTime", "airJumpProfile", 0, 0.5, 0.01, 0.1, "seconds an early jump press is remembered" },
  { "jumpHoldTime", "airJumpProfile", 0, 0.5, 0.01, 0, "vanilla rocket-jump hold phase (0 = one impulse)" },
  { "jumpInitialPercentage", "airJumpProfile", 0.1, 1, 0.05, 1, "share of jumpSpeed applied at once" },
  { "gravityMultiplier", "", 0.2, 4, 0.05, 1.5, "base gravity factor (rising)" },
  { "fallGravityFactor", "", 0.5, 4, 0.05, 1.7, "extra gravity while falling" },
  { "fastFallSpeed", "", 5, 100, 1, 30, "above this fall speed terminalGravityFactor applies" },
  { "terminalGravityFactor", "", 0.05, 2, 0.05, 0.4, "gravity factor beyond fastFallSpeed" },
  { "apexHangGravityFactor", "", 0.05, 1.5, 0.05, 0.5, "gravity at the apex while jump is held" },
  { "apexHangSpeedThreshold", "", 0, 20, 0.5, 4, "|vy| below which the apex hang applies" },
  { "maxFallSpeed", "", 10, 200, 1, 50, "fall speed limit (keep > 40 or fall damage never triggers)" },
  { "ceilingCornerCorrection", "", 0, 1.5, 0.05, 0.4, "tiles a jump is nudged around a ceiling corner" }
}

local defaults = {}     -- key -> number
local values = {}       -- key -> number
local enabled = true
local hint = ""
local note = ""
local noteTimer = 0
local heartbeat = 0
local baseLoaded = false

local function lookup(tbl, group, key)
  if type(tbl) ~= "table" then return nil end
  if group ~= "" then tbl = tbl[group] end
  if type(tbl) ~= "table" then return nil end
  return tonumber(tbl[key])
end

local function loadDefaults()
  local base = arsenal.get("base")
  local playerCfg = arsenal.try(root.assetJson, "/player.config:movementParameters")
  local actorCfg = arsenal.try(root.assetJson, "/default_actor_movement.config")
  for _, p in ipairs(PARAMS) do
    local key, group = p[1], p[2]
    defaults[key] = lookup(base, group, key) or lookup(playerCfg, group, key) or lookup(actorCfg, group, key) or p[6]
  end
end

local function loadValues()
  local move = arsenal.get("move")
  local params = type(move) == "table" and move.params or nil
  enabled = not (type(move) == "table" and move.enabled == false)
  for _, p in ipairs(PARAMS) do
    values[p[1]] = lookup(params, p[2], p[1]) or defaults[p[1]]
  end
end

local function isChanged(key)
  return math.abs((values[key] or 0) - (defaults[key] or 0)) > 1e-6
end

-- writes only what differs from the defaults, so untouched fields keep their engine behaviour
local function store()
  local params, any = {}, false
  for _, p in ipairs(PARAMS) do
    local key, group = p[1], p[2]
    if isChanged(key) then
      any = true
      if group == "" then
        params[key] = values[key]
      else
        params[group] = params[group] or {}
        params[group][key] = values[key]
      end
    end
  end
  arsenal.set("move", { enabled = enabled, params = any and params or nil })
  arsenal.ensureLab()
end

local function numberText(v, step)
  if step >= 1 then return string.format("%.0f", v) end
  if step >= 0.1 then return string.format("%.1f", v) end
  return string.format("%.2f", v)
end

-- a player.config.patch snippet (merge form, like assets/re/player.config.patch)
local function patchText()
  local top, groups, groupOrder = {}, {}, {}
  for _, p in ipairs(PARAMS) do
    local key, group = p[1], p[2]
    local line = string.format("\"%s\" : %s", key, numberText(values[key], math.min(p[5], 0.01)))
    if group == "" then
      top[#top + 1] = "    " .. line
    else
      if not groups[group] then groups[group] = {}; groupOrder[#groupOrder + 1] = group end
      table.insert(groups[group], "      " .. line)
    end
  end
  for _, group in ipairs(groupOrder) do
    top[#top + 1] = "    \"" .. group .. "\" : {\n" .. table.concat(groups[group], ",\n") .. "\n    }"
  end
  local changed = {}
  for _, p in ipairs(PARAMS) do
    if isChanged(p[1]) then
      changed[#changed + 1] = string.format("%s %s -> %s", p[1], numberText(defaults[p[1]], math.min(p[5], 0.01)),
        numberText(values[p[1]], math.min(p[5], 0.01)))
    end
  end
  local header = "// movement lab tuning. Changed: " .. (#changed > 0 and table.concat(changed, ", ") or "nothing")
  return header .. "\n{\n  \"movementParameters\" : {\n" .. table.concat(top, ",\n") .. "\n  }\n}"
end

local function say(text)
  note, noteTimer = text, 4
end

function init()
  ui.init("canvas")
  arsenal.paneInit("movement", true)
  arsenal.ensureLab()
  loadDefaults()
  loadValues()
end

function uninit()
  arsenal.paneUninit("movement")
end

function canvasClickEvent(position, button, isDown)
  ui.click(position, button, isDown)
end

function update(dt)
  if arsenal.paneUpdate("movement") then return end
  -- the lab effect publishes the base parameters a moment after it starts
  if not baseLoaded and type(arsenal.get("base")) == "table" then
    baseLoaded = true
    loadDefaults()
    loadValues()
  end
  heartbeat = heartbeat - dt
  if heartbeat <= 0 then
    heartbeat = 0.5
    arsenal.set("telemetryUntil", (arsenal.try(world.time) or 0) + 2)
  end
  noteTimer = math.max(0, noteTimer - dt)

  ui.begin()
  local w, h = ui.size()
  local dirty = false

  -- top bar
  local changedCount = 0
  for _, p in ipairs(PARAMS) do if isChanged(p[1]) then changedCount = changedCount + 1 end end
  if ui.toggle("enabled", 6, 4, 96, 12, "Overrides", enabled) then enabled = not enabled; dirty = true end
  if ui.button("resetAll", 110, 4, 74, 12, "Reset to defaults", { enabled = changedCount > 0 }) then
    for _, p in ipairs(PARAMS) do values[p[1]] = defaults[p[1]] end
    dirty = true
    say("all parameters back to their defaults")
  end
  if ui.button("print", 188, 4, 64, 12, "Print patch") then
    local text = patchText()
    sb.logInfo("[sandbox] movement lab player.config.patch snippet:\n%s", text)
    local copied = type(clipboard) == "table" and clipboard.setText and pcall(clipboard.setText, text)
    say(copied and "patch snippet copied to the clipboard and written to starbound.log"
      or "patch snippet written to starbound.log")
  end
  local hudOn = arsenal.get("hud") == true
  if ui.button("hud", 256, 4, 44, 12, hudOn and "HUD on" or "HUD off", { active = hudOn }) then
    if hudOn then
      arsenal.set("hud", false)
    else
      arsenal.set("hud", true)
      arsenal.openPane("movehud")
    end
  end
  ui.text(w - 6, 6, changedCount .. " changed", { align = "right", color = changedCount > 0 and ui.colors.accent or ui.colors.dim })

  -- live strip
  local t = arsenal.get("telemetry")
  if type(t) == "table" and type(t.velocity) == "table" then
    ui.text(6, 20, string.format("speed ^#ffd66e;%5.1f^reset;  vy %6.1f  ground %s  air %s s  last jump: height ^#ffd66e;%s^reset; length ^#ffd66e;%s^reset;",
      math.abs(t.velocity[1]), t.velocity[2], t.onGround and "yes" or "no", arsenal.fmt(t.airTime, 2),
      arsenal.fmt(t.jumpHeight, 2), arsenal.fmt(t.jumpLength, 2)), { color = ui.colors.text })
  else
    ui.text(6, 20, "live values: waiting for the lab effect", { color = ui.colors.dim })
  end

  -- header
  local top = 32
  ui.text(8, top, "parameter", { color = ui.colors.title })
  ui.text(300, top, "value", { color = ui.colors.title, align = "right" })
  ui.text(352, top, "default", { color = ui.colors.title, align = "right" })
  top = top + 10

  local rowH = 13
  local listH = h - top - 26
  local first, visible = ui.list("params", 4, top, w - 8, listH, rowH, #PARAMS)
  hint = ""
  for i = first, math.min(#PARAMS, first + visible - 1) do
    local p = PARAMS[i]
    local key, group, min, max, step = p[1], p[2], p[3], p[4], p[5]
    local y = top + (i - first) * rowH
    ui.row(5, y, w - 15, rowH, i, false)
    if ui.hover(5, y, w - 15, rowH) then hint = (group ~= "" and (group .. ".") or "") .. key .. ": " .. p[7] end
    local changed = isChanged(key)
    ui.text(8, y + 3, key, { color = changed and ui.colors.accent or ui.colors.text })
    local v, moved = ui.slider("s" .. i, 142, y + 1, 110, rowH - 2, values[key], min, max, { step = step, mark = defaults[key], enabled = enabled })
    if moved then values[key] = v; dirty = true end
    if ui.button("m" .. i, 256, y + 1, 10, rowH - 2, "-", { size = 6 }) then
      values[key] = math.max(min, values[key] - step); dirty = true
    end
    ui.text(300, y + 3, numberText(values[key], step), { align = "right", color = changed and ui.colors.title or ui.colors.text })
    if ui.button("p" .. i, 304, y + 1, 10, rowH - 2, "+", { size = 6 }) then
      values[key] = math.min(max, values[key] + step); dirty = true
    end
    ui.text(352, y + 3, numberText(defaults[key], step), { align = "right", color = ui.colors.dim })
    if ui.button("d" .. i, 358, y + 1, 30, rowH - 2, "reset", { size = 6, enabled = changed }) then
      values[key] = defaults[key]; dirty = true
    end
  end

  ui.text(6, h - 22, noteTimer > 0 and note or hint, { color = noteTimer > 0 and ui.colors.good or ui.colors.dim, wrap = w - 12 })
  ui.text(6, h - 11, "Applies instantly while this world is loaded. Liquids and zero-g always use the vanilla model.", { color = ui.colors.dim })

  if dirty then store() end
  ui.finish()
end
