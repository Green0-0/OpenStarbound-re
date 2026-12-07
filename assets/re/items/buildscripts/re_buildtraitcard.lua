-- Build script of re_traitcard: turns the instance parameter "traitId" into the card's
-- name ("<Trait Name> Card"), description, rarity (border colour) and icon. Only `config`
-- is changed; `parameters` stay { traitId = ... } so equal cards stack.

require "/scripts/re/traitcards.lua"

local RARITY = { common = "Common", uncommon = "Uncommon", rare = "Rare", legendary = "Legendary" }
local PRICE = { common = 250, uncommon = 600, rare = 1500, legendary = 5000 }
local CATEGORY = { melee = "melee", staff = "staff", gun = "gun" }

function build(directory, config, parameters, level, seed)
  local id = parameters.traitId
  if id == nil then id = config.traitId end
  local info = reTraitCards.traitInfo(id)
  if not info.known then
    if id ~= nil then
      config.shortdescription = "Faded Trait Card"
      config.description = "Whatever trait this card held is gone."
    end
    return config, parameters
  end

  config.shortdescription = info.name .. " Card"
  local fits = {}
  for _, category in ipairs(info.categories or {}) do fits[#fits + 1] = CATEGORY[category] or category end
  config.description = string.format("%s\n^#9a9a9a;Fits: %s. Bound: can be extracted.^reset;", info.description, table.concat(fits, ", "))
  config.rarity = RARITY[info.rarity] or config.rarity
  config.price = PRICE[info.rarity] or config.price

  local base = "/items/re/traits/card_" .. info.rarity
  config.inventoryIcon = base .. ".png"
  if info.hasIcon then
    -- the trait's own icon in the card window (8 px wide): full size when small, halved up to 16 px
    local ok, size = pcall(root.imageSize, info.icon)
    local largest = ok and size and math.max(size[1], size[2]) or 0
    local scale = largest > 0 and largest <= 8 and 1 or largest <= 16 and 0.5 or nil
    if largest > 0 and scale then
      config.inventoryIcon = {
        { image = base .. "_blank.png" },
        { image = info.icon, scale = scale }
      }
    end
  end
  return config, parameters
end
