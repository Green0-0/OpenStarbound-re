-- /items/buildscripts/cook/buildmeat.lua (owner I1, doc/cooking-overhaul/items.md)
-- Builder of every meat and fish item with a "cookMeat" config (C4 points them here).
-- Runs the original builder first (config "cookBaseBuilder", else buildfood.lua for rotting food), then
-- shows the creature / catch, planet and latent buffs of the "cook" tag (cookgen.meat) in the
-- "cookingredient" tooltip, with the creature's hue shift. Untagged meat only gains "No planet".
require "/scripts/cook/cookitems.lua"

function build(directory, config, parameters, level, seed)
  return cookitems.buildIngredient("meat", directory, config, parameters, level, seed)
end
