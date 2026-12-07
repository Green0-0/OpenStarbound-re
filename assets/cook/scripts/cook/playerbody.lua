-- cook: body-side food hooks that need the `player` table (player generic script context "cook_body",
-- added by /player.config.patch of the re_cooking source). Reference: runtime.md "Body hooks".
--
--  uti_mining: the matter manipulator (essential item "beamaxe", engine BeamMiningTool) mines with its
--    item parameter tileDamage. While the buff is active the parameter is set to base x (1 + v/100);
--    the item remembers cookMiningBase and cookMiningApplied. If something else rewrote tileDamage
--    (FU manipulator upgrades set absolute values) the new value becomes the base. When the buff ends the
--    base is written back. Checked every second; the item is only re-given when the value changes.
--  uti_pixels: every positive change of player.currency("money") (kills, containers, quests, selling...)
--    earns v/100 of it on top (fractions carried over); spending is ignored, and the bonus itself is
--    excluded from the next delta, so it never compounds.
require "/scripts/cook/bodyshared.lua"

local CS = cookBodyShared
local cookPlayerBody = { timer = 0 }

local function num(v, d) if type(v) == "number" then return v end return d end

function cookPlayerBody.mining()
  local ok, mm = pcall(player.essentialItem, "beamaxe")
  if not ok or type(mm) ~= "table" or not mm.name then return end
  local v = 0
  if CS.runsHook("uti_mining") then v = num(CS.totals().uti_mining, 0) end
  local p = type(mm.parameters) == "table" and mm.parameters or {}
  local current = num(p.tileDamage, nil)
  if current == nil then
    local okC, cfg = pcall(root.itemConfig, mm)
    current = okC and cfg and cfg.config and num(cfg.config.tileDamage, 1) or 1
  end
  local applied = num(p.cookMiningApplied, nil)
  local base = current
  if applied and math.abs(applied - current) < 1e-4 then base = num(p.cookMiningBase, current) end
  local want = base * math.max(0.1, 1 + v / 100)
  if v == 0 then
    if not applied then return end
    p.tileDamage = base
    p.cookMiningBase = nil
    p.cookMiningApplied = nil
  else
    if applied and math.abs(want - current) < 1e-4 then return end
    p.tileDamage = want
    p.cookMiningBase = base
    p.cookMiningApplied = want
  end
  mm.parameters = p
  player.giveEssentialItem("beamaxe", mm)
end

function cookPlayerBody.pixels()
  local money = player.currency("money")
  if type(money) ~= "number" then return end
  local last = cookPlayerBody.money
  cookPlayerBody.money = money
  if last == nil or money <= last then return end
  local v = 0
  if CS.runsHook("uti_pixels") then v = num(CS.totals().uti_pixels, 0) end
  if v <= 0 then cookPlayerBody.carry = 0 return end
  cookPlayerBody.carry = (cookPlayerBody.carry or 0) + (money - last) * v / 100
  local whole = math.floor(cookPlayerBody.carry)
  if whole >= 1 then
    cookPlayerBody.carry = cookPlayerBody.carry - whole
    player.addCurrency("money", whole)
    cookPlayerBody.money = money + whole
  end
end

local cookPlayerBodyPrevUpdate = update
function update(dt, ...)
  if cookPlayerBodyPrevUpdate then cookPlayerBodyPrevUpdate(dt, ...) end
  local okP, errP = pcall(cookPlayerBody.pixels)
  if not okP and not cookPlayerBody.loggedPixels then
    cookPlayerBody.loggedPixels = true
    sb.logWarn("cook: player body hooks (pixels) failed: %s", tostring(errP))
  end
  cookPlayerBody.timer = cookPlayerBody.timer - (dt or 0)
  if cookPlayerBody.timer <= 0 then
    cookPlayerBody.timer = 1
    local ok, err = pcall(cookPlayerBody.mining)
    if not ok and not cookPlayerBody.logged then
      cookPlayerBody.logged = true
      sb.logWarn("cook: player body hooks (mining) failed: %s", tostring(err))
    end
  end
end
