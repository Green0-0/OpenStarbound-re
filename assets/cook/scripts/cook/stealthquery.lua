-- cook: uti_stealth (buffs.md 8, "Monster aggro range -%"). Appended by .patch files of the re_cooking
-- source to the "scripts" of the monster behaviours that acquire targets with the queryEntity action
-- (modular/targeting.behavior, tracking.behavior). Behaviour scripts are an unordered set loaded with
-- require, so this file requires query.lua itself first, then wraps the global queryEntity once.
-- A player target with cookTotals.uti_stealth = v is dropped from the result while it is further than
-- range x (1 - v/100) (clamped to 0..75 %). Reads the player's networked status property through
-- world.entity(id):statusProperty (OpenStarbound); without that binding nothing changes.
-- Only target acquisition is affected: a monster that already has a target keeps it.

require "/scripts/actions/query.lua"

if not cookStealthWrapped and type(queryEntity) == "function" then
  cookStealthWrapped = true
  local origQueryEntity = queryEntity

  local function stealthOf(id)
    if type(world.entity) ~= "function" then return 0 end
    local ok, v = pcall(function()
      local e = world.entity(id)
      local t = e and e:statusProperty("cookTotals")
      return type(t) == "table" and t.uti_stealth or 0
    end)
    if not ok or type(v) ~= "number" or v <= 0 then return 0 end
    return math.min(v, 75) / 100
  end

  function queryEntity(args, board)
    local ok, result = origQueryEntity(args, board)
    if not ok or type(result) ~= "table" or type(result.list) ~= "table" or not args.range then return ok, result end
    local pos = args.position
    local kept = {}
    for _, id in ipairs(result.list) do
      local keep = true
      if world.entityType(id) == "player" then
        local s = stealthOf(id)
        if s > 0 then
          local p = world.entityPosition(id)
          if p and pos then
            local d = world.distance(p, pos)
            keep = math.sqrt(d[1] * d[1] + d[2] * d[2]) <= args.range * (1 - s)
          end
        end
      end
      if keep then kept[#kept + 1] = id end
    end
    if #kept == 0 then return false end
    return true, { entity = kept[1], list = kept }
  end
end
