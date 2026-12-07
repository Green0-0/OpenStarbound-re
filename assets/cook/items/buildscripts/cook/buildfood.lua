-- /items/buildscripts/cook/buildfood.lua (owner I1, doc/cooking-overhaul/items.md)
-- Builder of cook_food (parameter "cookFood", DESIGN 6) and of any item with a static "cookFood" config
-- (campfire standard food, C1: point their "builder" here; their original builder runs first).
-- Sets name, icon (+ directives), category, rarity by tier, price, rotting and the "cookfood" tooltip:
-- tier, fill, effectiveness, every buff at 100% (cookgen.describeBuff), latents with their source
-- (dropped ones greyed) and on-eat effects.
require "/scripts/cook/cookitems.lua"

function build(directory, config, parameters, level, seed)
  local instanceFood = type(parameters.cookFood) == "table"
  if not instanceFood then
    config, parameters = cookitems.chainBase(directory, config, parameters, level, seed)
  end
  local food = instanceFood and parameters.cookFood or config.cookFood
  if type(food) ~= "table" then return config, parameters end

  local ok, d = pcall(cookitems.foodDisplay, food, config)
  if not ok then
    sb.logWarn("[cook] buildfood: %s", tostring(d))
    return config, parameters
  end

  if instanceFood then
    config.shortdescription = d.name or config.shortdescription
    -- the icon may only exist in FU (vanilla-only profile): fall back instead of a broken item
    config.inventoryIcon = cookitems.safeIcon(d.icon, cookitems.DEFAULT_FOOD_ICON, d.directives)
    config.category = d.category
    if d.category == "drink" then config.emitters = { "drinking" } end
    config.rarity = d.rarity
    config.price = d.price
    local where = food.world and cookitems.worldName(food.world)
    config.description = string.format("A tier %d %s%s.", d.tier or 1,
      d.category == "drink" and "drink" or "dish", where and (" from a recipe found on " .. where) or "")

    -- Rotting (DESIGN 6): the recipe's original rottingMultiplier; 0 or false = never spoils.
    local rm = food.rottingMultiplier
    if rm == nil then rm = config.rottingMultiplier or 1.0 end
    if rm and rm > 0 then
      if not parameters.timeToRot then
        parameters.timeToRot = (root.assetJson("/items/rotting.config:baseTimeToRot") or 10800) * rm
      end
    else
      config.itemAgingScripts = nil
      parameters.timeToRot = nil
    end
  end

  config.tooltipKind = d.kind
  config.tooltipFields = config.tooltipFields or {}
  for k, v in pairs(d.fields) do config.tooltipFields[k] = v end
  config.tooltipFields.rotTimeLabel = cookitems.rotTimeText(parameters.timeToRot)
  return config, parameters
end
