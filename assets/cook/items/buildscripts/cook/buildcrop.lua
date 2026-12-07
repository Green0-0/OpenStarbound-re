-- /items/buildscripts/cook/buildcrop.lua (owner I1, doc/cooking-overhaul/items.md)
-- Builder of every crop item, seed and sapling with a "cookCrop" config (C3 points them here).
-- 1. runs the item's original builder (config "cookBaseBuilder", else buildfood.lua for rotting food,
--    buildsapling.lua for saplings, none for seeds), so rotting and the old tooltip fields keep working;
-- 2. resolves the plant tag (parameter "cook", cookgen.resolvePlant) and writes "variety" back;
-- 3. variety name, rarity, hue-shifted icon and the "cookingredient" tooltip (type, planet, rarity,
--    latents). Untagged items keep their look and only gain the "No planet" line.
require "/scripts/cook/cookitems.lua"

function build(directory, config, parameters, level, seed)
  return cookitems.buildIngredient("plant", directory, config, parameters, level, seed)
end
