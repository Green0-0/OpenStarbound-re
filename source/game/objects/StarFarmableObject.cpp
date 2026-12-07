#include "StarFarmableObject.hpp"
#include "StarLexicalCast.hpp"
#include "StarJsonExtra.hpp"
#include "StarRoot.hpp"
#include "StarAssets.hpp"
#include "StarRandom.hpp"
#include "StarPlantDatabase.hpp"
#include "StarPlant.hpp"
#include "StarWorldServer.hpp"
#include "StarTreasure.hpp"
#include "StarItemDrop.hpp"
#include "StarLogging.hpp"
#include "StarObjectDatabase.hpp"
#include "StarMaterialDatabase.hpp"
#include "StarItemDatabase.hpp"
#include "StarItem.hpp"
#include "StarXXHash.hpp"
#include "StarCookTags.hpp"
#include "StarPlayer.hpp"
#include "StarStatusController.hpp"

namespace Star {

FarmableObject::FarmableObject(ObjectConfigConstPtr config, Json const& parameters) : Object(config, parameters) {
  m_stages = configValue("stages", JsonArray({JsonObject()})).toArray();
  m_stage = configValue("startingStage", 0).toInt();

  m_stageAlt = -1;
  m_stageEnterTime = 0.0;
  m_nextStageTime = 0.0;
  m_finalStage = false;

  auto assets = Root::singleton().assets();
  m_minImmersion = configValue("minImmersion", 0).toFloat();
  m_maxImmersion = configValue("maxImmersion", 2).toFloat();
  m_immersion = SlidingWindow(assets->json("/farming.config:immersionWindow").toFloat(),
      assets->json("/farming.config:immersionResolution").toUInt(), (m_minImmersion + m_maxImmersion) / 2);

  m_consumeSoilMoisture = configValue("consumeSoilMoisture", true).toBool();
}

void FarmableObject::init(World* world, EntityId entityId, EntityMode mode, ConnectionId originConnection) {
  Object::init(world, entityId, mode, originConnection);

  // cook: a farmable whose config names a cookCrop but carries no "cook" tag (wild placement, or
  // a seed that never had one) gets a plant tag for the world it is on. Stored as an object
  // parameter, so it persists with the object and goes to its seed and harvest drops.
  if (mode == EntityMode::Master) {
    auto cookCrop = configValue("cookCrop");
    if (cookCrop.isType(Json::Type::String) && configValue("cook").isNull()) {
      Json worldTag = cookWorldTag(world);
      String worldId = worldTag.getString("id", "");
      JsonObject tag{{"kind", "plant"}, {"crop", cookCrop}, {"world", worldTag}};
      // Stable across runs and platforms: xxHash64, 31 bits so Lua and JSON keep it exact.
      if (configValue("cookWild") == Json(true)) {
        // Wild (biome-placed) farmables: seed from "<world id>:<x>:<y>", so varieties differ by spot.
        Vec2I pos = tilePosition();
        tag["seed"] = xxHash64(strf("{}:{}:{}", worldId, pos[0], pos[1])) & 0x7fffffff;
      } else {
        // Untagged seeds planted by players (shop seeds etc.): seed from the world id only and
        // flagged planted, so cookgen resolves them to the planet's common variety (no reroll farming).
        tag["seed"] = xxHash64(worldId) & 0x7fffffff;
        tag["planted"] = true;
      }
      cookSetParameter("cook", tag);
    }
  }
}

void FarmableObject::update(float dt, uint64_t currentStep) {
  Object::update(dt, currentStep);

  if (isMaster()) {
    if (m_nextStageTime == 0) {
      m_nextStageTime = world()->epochTime();
      enterStage(m_stage);
    }


    while (!m_finalStage && world()->epochTime() >= m_nextStageTime) {
      int lastStage = m_stage;
      enterStage(m_stage + 1);
      if (m_stage == lastStage)
        break;
    }

    // update immersion and check whether farmable should break
    m_immersion.update(bind(&Object::liquidFillLevel, this));
    if (m_immersion.average() > m_maxImmersion || m_immersion.average() < m_minImmersion)
      breakObject(false);
  }
}

bool FarmableObject::damageTiles(List<Vec2I> const& position, Vec2F const& sourcePosition, TileDamage const& tileDamage) {
  if ((tileDamage.type != TileDamageType::Beamish && tileDamage.type != TileDamageType::Blockish && tileDamage.type != TileDamageType::Plantish) || !harvest())
    return Object::damageTiles(position, sourcePosition, tileDamage);

  return false;
}

InteractAction FarmableObject::interact(InteractRequest const& request) {
  // cook: a player harvesting by hand rolls their cookHarvestLuck stat (0..0.75) for an extra crop.
  m_cookHarvestLuck = 0.0f;
  if (auto player = world()->get<Player>(request.sourceId))
    m_cookHarvestLuck = clamp(player->statusController()->stat("cookHarvestLuck"), 0.0f, 0.75f);
  harvest();
  m_cookHarvestLuck = 0.0f;
  return {};
}

bool FarmableObject::harvest() {
  if (isMaster() && m_stages.get(m_stage).contains("harvestPool")) {
    try {
      // cook: harvest luck of the interacting player (set by interact(), 0 otherwise).
      bool cookExtraCrop = m_cookHarvestLuck > 0 && Random::randf() < m_cookHarvestLuck;
      for (auto const& treasureItem : Root::singleton().treasureDatabase()->createTreasure(m_stages.get(m_stage).getString("harvestPool"), world()->threatLevel())) {
        // cook: crops and seeds of this farmable's crop inherit its "cook" tag; meat items
        // (cookMeat, e.g. FU meat plants) get a meat tag naming this object.
        ItemDescriptor descriptor = itemSafeDescriptor(treasureItem);
        if (auto tag = cookTagFor(descriptor)) {
          ItemDescriptor tagged = cookTagItem(descriptor, tag);
          // cook: one extra crop (not the seed, which is this object's own item) on a lucky roll.
          if (cookExtraCrop && tagged.name() != name()) {
            tagged = ItemDescriptor(tagged.name(), tagged.count() + 1, tagged.parameters());
            cookExtraCrop = false;
          }
          world()->addEntity(ItemDrop::createRandomizedDrop(tagged, position()),originConnection());
        } else if (auto meatTag = cookMeatTagFor(descriptor)) {
          world()->addEntity(ItemDrop::createRandomizedDrop(cookTagItem(descriptor, meatTag), position()),originConnection());
        } else {
          world()->addEntity(ItemDrop::createRandomizedDrop(treasureItem, position()),originConnection());
        }
      }
    } catch (StarException const& e) {
      Logger::warn("Failed to create treasure for farmable object '{}': {}", name(), outputException(e, false));
    }

    if (m_stages.get(m_stage).contains("resetToStage")) {
      m_nextStageTime = world()->epochTime();
      enterStage(m_stages.get(m_stage).getInt("resetToStage"));
    } else
      breakObject(true);

    return true;
  }
  return false;
}

int FarmableObject::stage() const {
  return m_stage;
}

void FarmableObject::enterStage(int newStage) {
  newStage = clamp<int>(newStage, 0, m_stages.size() - 1);

  // attempt to consume water from the soil if needed
  if (m_consumeSoilMoisture && newStage > m_stage) {
    if (auto orientation = currentOrientation()) {
      auto assets = Root::singleton().assets();
      auto materialDatabase = Root::singleton().materialDatabase();
      auto wetToDryMods = assets->json("/farming.config:wetToDryMods");

      // try to transform all anchor spaces, back out and reset stage time if
      // they're not wet
      for (auto anchor : orientation->anchors) {
        auto pos = tilePosition() + anchor.position;
        if (auto newMod = wetToDryMods.optString(materialDatabase->modName(world()->mod(pos, anchor.layer)))) {
          world()->modifyTile(pos, PlaceMod{anchor.layer, materialDatabase->modId(*newMod), MaterialHue()}, true);
        } else {
          Vec2F durationRange = jsonToVec2F(m_stages.get(m_stage).get("duration", JsonArray({0, 0})));
          m_nextStageTime = world()->epochTime() + Random::randf(durationRange[0], durationRange[1]) * cookGrowthMult(); // cook: growth mult

          return;
        }
      }
    }
  }

  // TODO: remove this hacky tree stuff and make plants handle it
  if (m_stages.get(newStage).getBool("tree", false)) {
    String stemName = configValue("stemName").toString();
    float stemHueShift = configValue("stemHueShift", 0).toFloat();
    String foliageName = configValue("foliageName", "").toString();
    float foliageHueShift = configValue("foliageHueShift", 0).toFloat();
    Vec2I position = tilePosition();

    TreeVariant tv;
    auto plantDatabase = Root::singleton().plantDatabase();
    if (!foliageName.empty())
      tv = plantDatabase->buildTreeVariant(stemName, stemHueShift, foliageName, foliageHueShift);
    else
      tv = plantDatabase->buildTreeVariant(stemName, stemHueShift);

    auto plant = plantDatabase->createPlant(tv, Random::randi64());
    plant->setTilePosition(position);
    // cook: a sapling carrying a "cook" tag passes it to the tree (its drops and saplings).
    if (auto cookTag = configValue("cook"))
      plant->cookSetTag(cookTag);

    if (anySpacesOccupied(plant->spaces()) || !allSpacesOccupied(plant->roots())) {
      newStage = 0;
    } else {
      world()->timer(2.f / 60.f, [plant](World* world) {
        world->addEntity(plant);
      });

      m_finalStage = true;
      breakObject(true);
      return;
    }
  }

  if (newStage == (int)m_stages.size() - 1) {
    m_finalStage = true;
  } else {
    m_finalStage = false;
    m_stageEnterTime = m_nextStageTime;
    Vec2F durationRange = jsonToVec2F(m_stages.get(newStage).get("duration", JsonArray({0, 0})));
    m_nextStageTime += Random::randf(durationRange[0], durationRange[1]) * cookGrowthMult(); // cook: growth mult
  }

  m_interactive.set(m_stages.get(newStage).contains("harvestPool"));

  // keep the same variant if stages have same number of alts
  if (m_stageAlt == -1 || m_stages.get(newStage).getInt("alts", 1) != m_stages.get(m_stage).getInt("alts", 1))
    m_stageAlt = Random::randInt(m_stages.get(newStage).getInt("alts", 1) - 1);

  m_stage = newStage;

  setImageKey("stage", toString(m_stage));
  setImageKey("alt", toString(m_stageAlt));
}

Json FarmableObject::cookTagFor(ItemDescriptor const& item) const {
  auto tag = configValue("cook");
  auto cookCrop = configValue("cookCrop");
  if (!tag.isType(Json::Type::Object) || !cookCrop.isType(Json::Type::String) || item.isNull())
    return {};
  auto itemPtr = Root::singleton().itemDatabase()->itemShared(item);
  if (!itemPtr || itemPtr->instanceValue("cookCrop") != cookCrop)
    return {};
  return tag;
}

Json FarmableObject::cookMeatTagFor(ItemDescriptor const& item) const {
  if (item.isNull())
    return {};
  auto itemPtr = Root::singleton().itemDatabase()->itemShared(item);
  auto cookMeat = itemPtr ? itemPtr->instanceValue("cookMeat") : Json();
  if (!cookMeat.isType(Json::Type::String))
    return {};
  auto ownTag = configValue("cook");
  Json worldTag = ownTag.isType(Json::Type::Object) ? ownTag.get("world", {}) : Json();
  if (!worldTag.isType(Json::Type::Object))
    worldTag = cookWorldTag(world());
  return JsonObject{{"kind", cookMeat}, {"monster", name()}, {"world", worldTag}};
}

Maybe<ItemDescriptor> FarmableObject::cookDropItem(ItemDescriptor const& item) const {
  if (auto tag = cookTagFor(item))
    return cookTagItem(item, tag);
  return {};
}

float FarmableObject::cookGrowthMult() const {
  auto mult = configValue("cookGrowthMult");
  if (mult.canConvert(Json::Type::Float) && mult.toFloat() > 0)
    return mult.toFloat();
  return 1.0f;
}

void FarmableObject::readStoredData(Json const& diskStore) {
  Object::readStoredData(diskStore);

  m_stage = diskStore.getInt("stage");
  m_stageAlt = diskStore.getInt("stageAlt");
  m_stageEnterTime = diskStore.getDouble("stageEnterTime");
  m_nextStageTime = diskStore.getDouble("nextStageTime");

  m_finalStage = (m_stage == (int)m_stages.size() - 1);
  setImageKey("stage", toString(m_stage));
  setImageKey("alt", toString(m_stageAlt));
}

Json FarmableObject::writeStoredData() const {
  return Object::writeStoredData().setAll({
      {"stage", m_stage},
      {"stageAlt", m_stageAlt},
      {"stageEnterTime", m_stageEnterTime},
      {"nextStageTime", m_nextStageTime}
    });
}

}
