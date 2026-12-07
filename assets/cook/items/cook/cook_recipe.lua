-- cook_recipe active item (owner I1, doc/cooking-overhaul/items.md, DESIGN 6).
-- Rolling: active items only run while held, so the card rolls the first time a player holds it:
-- cookgen.pickRecipe (unless the parameter "recipe" is set) then cookgen.rollRecipe with
--  * its "cookOrigin" world tag when present (stamped by the engine when the card entered a world: chest,
--    drop; items with "cookRecipeItem"), so it is tagged and tiered by the planet it was FOUND on. A plantless
--    origin can never be read ("Smudged Recipe"); there is no fallback to the current world.
--  * else the current world tag (world.cookWorld): quest rewards, merchant purchases. On ships, moons and
--    other plantless worlds it stays "Unread Recipe" and keeps retrying while held.
-- Learning: left click stores the rolled recipe in the player property "cookRecipes" ({ uid = cookRecipe })
-- and consumes the card. A recipe already known (same uid) is refused and the card kept.
require "/scripts/cook/cookitems.lua"

function init()
  self.swingTime = config.getParameter("swingTime", 0.15)
  self.rollRetry = config.getParameter("rollRetry", 1.0)
  self.retryTimer = 0
  animator.setGlobalTag("directives", "")
  activeItem.setArmAngle(-math.pi / 2)
  local recipe = config.getParameter("cookRecipe")
  if recipe then
    applyDisplay(recipe)
  else
    tryRoll()
  end
end

function update(dt, fireMode, shiftHeld)
  updateAim()

  if not config.getParameter("cookRecipe") then
    self.retryTimer = self.retryTimer - dt
    if self.retryTimer <= 0 then
      self.retryTimer = self.rollRetry
      tryRoll()
    end
  end

  if not self.swingTimer and fireMode == "primary" and not self.fireLatched then
    self.fireLatched = true
    self.swingTimer = self.swingTime
  end
  if fireMode ~= "primary" then self.fireLatched = false end

  if self.swingTimer then
    self.swingTimer = math.max(0, self.swingTimer - dt)
    activeItem.setArmAngle((-math.pi / 2) * (self.swingTimer / self.swingTime))
    if self.swingTimer == 0 then
      self.swingTimer = nil
      activeItem.setArmAngle(-math.pi / 2)
      learn()
    end
  end
end

-- Returns the rolled recipe, or nil and a reason.
function tryRoll()
  local recipe = config.getParameter("cookRecipe")
  if recipe then return recipe end
  if self.smudged then return nil, cookitems.SMUDGED end
  if not player then return nil, "Only a player can read this." end

  local origin = config.getParameter("cookOrigin")
  local tag = type(origin) == "table" and origin or cookitems.currentWorld()
  if not tag then return nil, "The writing will not settle here." end
  local info = cookitems.call("worldInfo", tag)
  if type(info) ~= "table" then return nil, "The recipe cannot be read right now." end
  if not info.hasPlants then
    if tag == origin then
      self.smudged = true
      applyDisplay(nil)
      return nil, cookitems.SMUDGED
    end
    return nil, "The handwriting only makes sense on a planet with plant life."
  end

  local seed = sb.makeRandomSource():randu32()
  local recipeId = config.getParameter("recipe") or cookitems.call("pickRecipe", tag, seed)
  if not recipeId then return nil, "No recipe could be found for this world." end
  recipe = cookitems.call("rollRecipe", recipeId, tag, seed)
  if type(recipe) ~= "table" then return nil, "The recipe cannot be read right now." end

  activeItem.setInstanceValue("cookRecipe", recipe)
  applyDisplay(recipe)
  return recipe
end

-- Same display as the builder (buildrecipe.lua). Rarity and price are stored as instance values, so every
-- rebuild of the descriptor (pickup, container, relog, other clients) shows them; the live Item object
-- caches both at construction and no Lua callback refreshes that cache (see items.md).
function applyDisplay(recipe)
  local ok, d = pcall(cookitems.recipeDisplay, recipe, config.getParameter("cookOrigin"))
  if not ok then return end
  activeItem.setShortDescription(d.name)
  activeItem.setDescription(d.description)
  activeItem.setInventoryIcon(d.icon)
  activeItem.setInstanceValue("tooltipFields", d.fields)
  activeItem.setInstanceValue("rarity", d.rarity)
  activeItem.setInstanceValue("price", d.price)
  local hue = recipe and cookitems.directives(recipe.hueShift, recipe.saturation) or ""
  animator.setGlobalTag("directives", hue)
end

function learn()
  local recipe, reason = tryRoll()
  if not recipe then
    say(reason)
    animator.playSound("error")
    return
  end
  local known = player.getProperty("cookRecipes", {})
  if type(known) ~= "table" then known = {} end
  local uid = recipe.uid or string.format("%s/%s/%s", recipe.world and recipe.world.id or "", recipe.recipe,
    recipe.seed or 0)
  if known[uid] then
    say("You already know this recipe.")
    animator.playSound("error")
    return
  end
  known[uid] = recipe
  player.setProperty("cookRecipes", known)
  animator.playSound("learn")
  local d = cookitems.recipeDisplay(recipe)
  say("Learned " .. (d.name or "a recipe") .. ".")
  item.consume(1)
end

function say(text)
  if player and player.radioMessage then
    player.radioMessage({ messageId = "cook_recipe_" .. tostring(sb.makeRandomSource():randu32()), unique = false,
      text = text })
  end
end

function updateAim()
  local aimAngle, aimDirection = activeItem.aimAngleAndDirection(0, activeItem.ownerAimPosition())
  activeItem.setFacingDirection(aimDirection)
end
