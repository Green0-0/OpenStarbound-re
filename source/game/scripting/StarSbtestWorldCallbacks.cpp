#include "StarSbtestWorldCallbacks.hpp"
#include "StarWorldServer.hpp"
#include "StarRoot.hpp"
#include "StarMaterialDatabase.hpp"
#include "StarLiquidsDatabase.hpp"
#include "StarActorEntity.hpp"
#include "StarStatusController.hpp"
#include "StarDamage.hpp"
#include "StarSky.hpp"
#include "StarJsonExtra.hpp"
#include "StarWorldTemplate.hpp"
#include "StarWorldParameters.hpp"

namespace Star {

bool sbtestSetTile(WorldServer* world, Vec2I const& pos, TileLayer layer, Json const& material) {
  auto materialDb = Root::singleton().materialDatabase();
  MaterialId id = EmptyMaterialId;
  if (material.isType(Json::Type::String) && !material.toString().empty() && material.toString() != "empty")
    id = materialDb->materialId(material.toString());
  else if (material.canConvert(Json::Type::Int))
    id = (MaterialId)material.toUInt();
  auto tile = world->modifyServerTile(pos, true);
  if (!tile)
    return false;
  if (layer == TileLayer::Foreground) {
    tile->foreground = id;
    tile->foregroundMod = NoModId;
    tile->foregroundHueShift = 0;
    tile->foregroundColorVariant = DefaultMaterialColorVariant;
    tile->updateCollision(materialDb->materialCollisionKind(id));
    if (materialDb->blocksLiquidFlow(id))
      tile->liquid = LiquidStore();
  } else {
    tile->background = id;
    tile->backgroundMod = NoModId;
    tile->backgroundHueShift = 0;
    tile->backgroundColorVariant = DefaultMaterialColorVariant;
  }
  return true;
}

void sbtestForceWeather(WorldServer* world, String const& weatherName) {
  world->setWeather(weatherName, true);
  int height = (int)world->geometry().height();
  for (int y = 0; y < height; y += 8)
    world->setWeather(Vec2F(0, y), weatherName, true);
}

LuaCallbacks makeSbtestWorldCallbacks(function<WorldServer*()> getWorld) {
  LuaCallbacks callbacks;

  auto requireWorld = [getWorld]() -> WorldServer* {
    auto w = getWorld();
    if (!w)
      throw StarException("sbtest: no server world available");
    return w;
  };
  auto actor = [requireWorld](EntityId id) -> ActorEntity* {
    return dynamic_cast<ActorEntity*>(requireWorld()->entity(id).get());
  };

  callbacks.registerCallback("worldInfo", [requireWorld]() -> Json {
    auto w = requireWorld();
    auto size = w->geometry().size();
    JsonObject info{
      {"size", JsonArray{size[0], size[1]}},
      {"timeOfDay", w->timeOfDay()},
      {"dayLength", w->dayLength()},
      {"threatLevel", w->threatLevel()},
      {"worldId", w->worldId()}
    };
    if (w->worldTemplate()) {
      if (auto params = w->worldTemplate()->worldParameters())
        info["worldParameters"] = diskStoreVisitableWorldParameters(params);
    }
    return info;
  });

  callbacks.registerCallback("entityCount", [requireWorld]() -> size_t {
    return requireWorld()->entityIds().size();
  });

  callbacks.registerCallback("damage", [requireWorld](EntityId id, float amount, Maybe<String> damageType, Maybe<String> kind, Maybe<EntityId> sourceId) -> Json {
    auto w = requireWorld();
    auto entity = w->entity(id);
    if (!entity)
      return JsonObject{{"applied", false}, {"error", "no such entity"}};
    DamageRequest request(HitType::Hit, DamageTypeNames.getLeft(damageType.value("IgnoresDef")), amount, Vec2F(),
        sourceId.value(NullEntityId), kind.value(""), {});
    auto notifications = entity->applyDamage(request);
    JsonArray notes;
    for (auto const& n : notifications) {
      notes.append(n.toJson());
      if (sourceId) {
        if (auto source = w->entity(*sourceId))
          if (source->entityId() != id)
            source->damagedOther(n);
      }
    }
    return JsonObject{{"applied", true}, {"notifications", notes}};
  });

  callbacks.registerCallback("removeEntity", [requireWorld](EntityId id, Maybe<bool> die) -> bool {
    auto w = requireWorld();
    if (!w->entity(id))
      return false;
    w->removeEntity(id, die.value(true));
    return true;
  });

  callbacks.registerCallback("setTile", [requireWorld](Vec2I pos, String layer, Json material) -> bool {
    return sbtestSetTile(requireWorld(), pos, TileLayerNames.getLeft(layer), material);
  });

  callbacks.registerCallback("fillRect", [requireWorld](RectI rect, String layer, Json material) -> size_t {
    auto w = requireWorld();
    auto l = TileLayerNames.getLeft(layer);
    size_t n = 0;
    for (int x = rect.xMin(); x < rect.xMax(); ++x)
      for (int y = rect.yMin(); y < rect.yMax(); ++y)
        n += sbtestSetTile(w, {x, y}, l, material) ? 1 : 0;
    return n;
  });

  callbacks.registerCallback("setLiquid", [requireWorld](Vec2I pos, Json liquid, Maybe<float> level) -> bool {
    auto w = requireWorld();
    auto liquidsDb = Root::singleton().liquidsDatabase();
    LiquidId id = EmptyLiquidId;
    if (liquid.isType(Json::Type::String) && !liquid.toString().empty())
      id = liquidsDb->liquidId(liquid.toString());
    float l = id == EmptyLiquidId ? 0.0f : level.value(1.0f);
    w->setLiquid(pos, id, l, l);
    w->activateLiquidLocation(pos);
    return true;
  });

  callbacks.registerCallback("setTimeOfDay", [requireWorld](float fraction) {
    auto sky = requireWorld()->sky();
    double dayLength = sky->dayLength();
    if (dayLength > 0)
      sky->setEpochTime(std::floor(sky->epochTime() / dayLength) * dayLength + fraction * dayLength);
  });

  callbacks.registerCallback("setGravity", [requireWorld](float gravity) {
    auto w = requireWorld();
    w->setDungeonGravity(NoDungeonId, gravity);
    w->setDungeonGravity(ConstructionDungeonId, gravity);
  });

  // name nil / "" / "clear" -> no weather anywhere, forced (does not change by itself)
  callbacks.registerCallback("setWeather", [requireWorld](Maybe<String> name) {
    sbtestForceWeather(requireWorld(), name.value("clear"));
  });

  callbacks.registerCallback("placeDungeon", [requireWorld](String name, Vec2I pos, Maybe<bool> force) -> bool {
    return requireWorld()->placeDungeon(name, pos, {}, force.value(true));
  });

  // Hosts that manage simulation regions themselves (sim tool) override these two.
  callbacks.registerCallback("keepAlive", [requireWorld](RectI rect) {
    requireWorld()->generateRegion(rect);
  });
  callbacks.registerCallback("trackEntity", [](EntityId) {});

  callbacks.registerCallback("applyStatusEffect", [actor](EntityId id, String effect, Maybe<float> duration, Maybe<EntityId> sourceId) -> bool {
    auto a = actor(id);
    if (!a || !a->statusController())
      return false;
    a->statusController()->addEphemeralEffect(EphemeralStatusEffect{UniqueStatusEffect(effect), duration}, sourceId);
    return true;
  });

  callbacks.registerCallback("stat", [actor](EntityId id, String name) -> Maybe<float> {
    auto a = actor(id);
    if (!a || !a->statusController())
      return {};
    return a->statusController()->stat(name);
  });

  callbacks.registerCallback("resource", [actor](EntityId id, String name) -> Maybe<float> {
    auto a = actor(id);
    if (!a || !a->statusController() || !a->statusController()->isResource(name))
      return {};
    return a->statusController()->resource(name);
  });

  callbacks.registerCallback("statusEffects", [actor](EntityId id) -> Json {
    auto a = actor(id);
    if (!a || !a->statusController())
      return Json();
    JsonArray effects;
    for (auto const& e : a->statusController()->activeUniqueStatusEffectSummary())
      effects.append(e.first);
    return effects;
  });

  return callbacks;
}

}
