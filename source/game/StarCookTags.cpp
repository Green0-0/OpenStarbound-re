#include "StarCookTags.hpp"
#include "StarWorldServer.hpp"
#include "StarWorldClient.hpp"
#include "StarUniverseClient.hpp"
#include "StarWorldTemplate.hpp"
#include "StarWorldParameters.hpp"
#include "StarCelestialParameters.hpp"
#include "StarWarping.hpp"
#include "StarCasting.hpp"
#include "StarFormat.hpp"
#include "StarItem.hpp"
#include "StarItemBag.hpp"
#include "StarItemDatabase.hpp"
#include "StarRoot.hpp"

namespace Star {

// cook: see StarCookTags.hpp and doc/cooking-overhaul/engine.md section E1.
Json cookWorldTag(World const* world) {
  WorldTemplateConstPtr worldTemplate;
  String id;
  if (auto serverWorld = as<WorldServer>(world)) {
    worldTemplate = serverWorld->worldTemplate();
    id = serverWorld->worldId();
  } else if (auto clientWorld = as<WorldClient>(world)) {
    if (clientWorld->inWorld())
      worldTemplate = clientWorld->currentTemplate();
    // Non-celestial worlds only: the client learns its world id from the universe client context.
    if (!clientWorld->isHeadless()) {
      if (auto universe = clientWorld->universeClient())
        id = printWorldId(universe->playerWorld());
    }
  }

  String type = "unknown";
  String biome;
  String name;
  float threat = 0.0f;
  bool celestial = false;

  if (worldTemplate) {
    threat = worldTemplate->threatLevel();

    if (auto const& celestialParameters = worldTemplate->celestialParameters()) {
      // Same string as printWorldId(CelestialWorldId) on the server, derived from the template so
      // that it never depends on client context timing.
      celestial = true;
      id = strf("CelestialWorld:{}", celestialParameters->coordinate());
      name = celestialParameters->name();
    }

    if (auto worldParameters = worldTemplate->worldParameters()) {
      type = worldParameters->typeName;
      if (auto terrestrial = as<TerrestrialWorldParameters>(worldParameters))
        biome = terrestrial->primaryBiome;
      else if (auto asteroids = as<AsteroidsWorldParameters>(worldParameters))
        biome = asteroids->asteroidBiome;
      else if (auto floating = as<FloatingDungeonWorldParameters>(worldParameters))
        biome = floating->biome.value();
    }
  }

  if (id == "Nowhere")
    id = "";

  int tier = clamp<int>((int)std::lround(threat), 1, 7);

  return JsonObject{
    {"id", id},
    {"type", type},
    {"biome", biome},
    {"threat", threat},
    {"tier", tier},
    {"name", name},
    {"celestial", celestial}
  };
}

ItemDescriptor cookTagItem(ItemDescriptor const& item, Json const& tag) {
  if (tag.isNull())
    return ItemDescriptor(item.name(), item.count(), item.parameters().eraseKey("cook"));
  return item.applyParameters(JsonObject{{"cook", tag}});
}

bool cookNeedsOrigin(ItemConstPtr const& item) {
  if (!item || item->empty())
    return false;
  if (!item->config().get("cookRecipeItem", Json()).optBool().value(false))
    return false;
  return item->parameters().get("cookOrigin", Json()).isNull();
}

ItemPtr cookStampOrigin(ItemPtr const& item, World const* world) {
  if (!world || !cookNeedsOrigin(item))
    return item;
  auto descriptor = item->descriptor().applyParameters(JsonObject{{"cookOrigin", cookWorldTag(world)}});
  return Root::singleton().itemDatabase()->item(descriptor);
}

void cookStampOrigins(ItemBag& bag, World const* world) {
  if (!world)
    return;
  auto& items = bag.items();
  for (auto& item : items) {
    if (cookNeedsOrigin(item))
      item = cookStampOrigin(item, world);
  }
}

}
