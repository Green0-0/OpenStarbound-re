-- /items/buildscripts/cook/buildrecipe.lua (owner I1, doc/cooking-overhaul/items.md)
-- Builder of cook_recipe: name, card icon recoloured by the recipe's hue shift, rarity by tier, price and
-- the "cookrecipe" tooltip (tier, station, planet, typed inputs, fixed / random buffs). Unrolled cards
-- (no "cookRecipe" parameter yet) show as "Unread Recipe" (with the engine-stamped "cookOrigin", where it was
-- found) or "Smudged Recipe" when that origin has no plant life. The active item (cook_recipe.lua) applies the
-- same display through cookitems.recipeDisplay right after it rolls.
require "/scripts/cook/cookitems.lua"

function build(directory, config, parameters, level, seed)
  local ok, d = pcall(cookitems.recipeDisplay, parameters.cookRecipe, parameters.cookOrigin)
  if not ok then
    sb.logWarn("[cook] buildrecipe: %s", tostring(d))
    return config, parameters
  end
  config.shortdescription = d.name
  config.description = d.description
  config.inventoryIcon = d.icon
  config.rarity = d.rarity
  config.price = d.price
  config.tooltipKind = d.kind
  config.tooltipFields = config.tooltipFields or {}
  for k, v in pairs(d.fields) do config.tooltipFields[k] = v end
  return config, parameters
end
