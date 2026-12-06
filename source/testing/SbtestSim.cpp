// sbtest_tool sim (tier 3): run one Lua scenario inside a headless server world.
//
// Design (details in testing/docs/sim.md):
//  - No UniverseServer / WorldServerThread. A WorldServer is built directly and
//    stepped in a tight loop on this thread, so the world runs as fast as the
//    CPU allows (`--realtime` sleeps to 60 Hz instead).
//  - The scenario runs in a server world Lua context (the same component type
//    WorldServer uses for its own world scripts) with `world`, `root`, `sb`,
//    the `testing` host table (DESIGN.md section 4) and, in player mode,
//    `player`. /sbtest/lua/sim_host.lua wires it to sbtest.lua.
//  - Player mode uses a server-mastered Player entity (Player::init in Master
//    mode on the WorldServer) driven through testing.player* callbacks, plus a
//    virtual "observer" client connection whose WorldClientState points at the
//    player so the server treats it like a connected player (world.players(),
//    monitoring regions, natural spawning).

#include "SbtestCommon.hpp"
#include "StarSbtestWorldCallbacks.hpp"
#include "StarAssets.hpp"
#include "StarFile.hpp"
#include "StarJsonExtra.hpp"
#include "StarLexicalCast.hpp"
#include "StarRandom.hpp"
#include "StarTime.hpp"
#include "StarIODevice.hpp"
#include "StarWorldServer.hpp"
#include "StarWorldTemplate.hpp"
#include "StarWorldParameters.hpp"
#include "StarWorldStructure.hpp"
#include "StarCelestialDatabase.hpp"
#include "StarWarping.hpp"
#include "StarSky.hpp"
#include "StarPlayer.hpp"
#include "StarClientContext.hpp"
#include "StarStatistics.hpp"
#include "StarQuestManager.hpp"
#include "StarQuests.hpp"
#include "StarPlayerFactory.hpp"
#include "StarPlayerInventory.hpp"
#include "StarPlayerTech.hpp"
#include "StarItemDatabase.hpp"
#include "StarItem.hpp"
#include "StarSpeciesDatabase.hpp"
#include "StarMaterialDatabase.hpp"
#include "StarLiquidsDatabase.hpp"
#include "StarStatusController.hpp"
#include "StarActorEntity.hpp"
#include "StarDamage.hpp"
#include "StarDamageTypes.hpp"
#include "StarNetPackets.hpp"
#include "StarWorldClientState.hpp"
#include "StarUniverseSettings.hpp"
#include "StarLuaRoot.hpp"
#include "StarPlayerLuaBindings.hpp"
#include "StarLuaGameConverters.hpp"
#include "StarEntityMap.hpp"
#include "StarMovementController.hpp"
#include "StarActorMovementController.hpp"

namespace Star {
namespace Sbtest {

namespace {

ConnectionId const ObserverConnectionId = MinClientConnectionId;

struct PlayerControlState {
  int ticks = 0;          // remaining ticks with these controls
  bool left = false, right = false, up = false, down = false, jump = false;
  bool walk = false;      // shift-walk
  bool primary = false, alt = false;
  int special = 0;
  Maybe<Vec2F> aim;
  bool firingPrimary = false, firingAlt = false;
};

String resolveScenarioPath(String const& arg) {
  String s = arg;
  s = s.replace("\\", "/");
  if (auto i = s.find("/sbtest/scenarios/"); i != NPos)
    return s.substr(i);
  if (s.beginsWith("sbtest/scenarios/"))
    return "/" + s;
  if (s.beginsWith("/"))
    return s;
  if (!s.endsWith(".lua"))
    s = s + ".lua";
  return "/sbtest/scenarios/" + s;
}

JsonObject parseHeader(String const& source) {
  JsonObject header;
  for (auto const& rawLine : source.split('\n')) {
    String line = rawLine.trim();
    if (line.empty())
      continue;
    if (!line.beginsWith("--"))
      break;
    if (!line.beginsWith("--!"))
      continue;
    String body = line.substr(3);
    auto colon = body.find(':');
    if (colon == NPos)
      continue;
    String key = body.substr(0, colon).trim();
    String value = body.substr(colon + 1);
    // strip trailing "-- comment"
    if (auto c = value.find("--"); c != NPos)
      value = value.substr(0, c);
    header[key] = value.trim();
  }
  return header;
}

bool truthy(Json const& v, bool def = false) {
  if (v.isNull())
    return def;
  if (v.isType(Json::Type::Bool))
    return v.toBool();
  if (v.isType(Json::Type::String)) {
    auto s = v.toString().toLower();
    return s == "true" || s == "yes" || s == "1";
  }
  if (v.canConvert(Json::Type::Float))
    return v.toDouble() != 0;
  return def;
}

Json parseParamValue(String const& v) {
  try {
    return Json::parseJson(v);
  } catch (...) {
    return v;
  }
}

double percentile(List<double> values, double p) {
  if (values.empty())
    return 0.0;
  values.sort();
  size_t idx = (size_t)std::min<double>(values.size() - 1, std::floor(p * (values.size() - 1) + 0.5));
  return values[idx];
}

}

class SimHost {
public:
  int run(ToolArgs const& args);

private:
  // setup
  bool loadScenario(String& error);
  void buildWorld();
  void buildArena(Json const& spec, Vec2U size);
  void finishWorldSetup();
  void createPlayer();
  void setupObserver();
  void updateObserver();
  void keepAlive();
  LuaCallbacks makeTestingCallbacks();

  // per tick
  void applyPlayerControls();

  // results
  void onEvent(Json const& event);
  void onFinish(Json const& result);
  Json synthesizeResult(String const& status, String const& error);
  int writeResult(Json result);
  static int exitCodeFor(String const& status);

  // helpers
  ActorEntity* actor(EntityId id);
  bool setTile(Vec2I const& pos, TileLayer layer, Json const& material);
  ItemPtr makeItem(Json const& descriptor);

  ToolArgs m_args;
  RootUPtr m_root;
  String m_scenarioPath;
  String m_outDir;
  uint64_t m_seed = 1234;
  JsonObject m_params;
  JsonObject m_header;
  unsigned m_timeout = 3600;
  bool m_realtime = false;
  bool m_wantPlayer = false;

  Json m_worldSpec;
  Json m_playerSpec;
  String m_worldType;
  String m_celestialCoordinate;
  WorldServerPtr m_world;
  Vec2F m_spawnPoint;
  Maybe<RectI> m_arenaRect;
  List<RectI> m_keepAliveRegions;
  HashSet<EntityId> m_trackedEntities;
  double m_worldBuildSeconds = 0;
  bool m_observer = false;
  unique_ptr<WorldClientState> m_observerState; // created after Root exists

  PlayerPtr m_player;
  PlayerControlState m_control;

  shared_ptr<WorldServer::ScriptComponent> m_script;

  // results
  Mutex m_resultMutex;
  FilePtr m_events;
  bool m_finished = false;
  Json m_result;
  JsonArray m_checks;
  JsonObject m_metrics;
  JsonArray m_logs;
  JsonArray m_artifacts;
  uint64_t m_ticks = 0;
  double m_startWall = 0;
  List<double> m_tickMs;
  size_t m_entityMax = 0;
  uint64_t m_rootErrors = 0, m_rootWarnings = 0;
  atomic<bool> m_resultWritten{false};
};

int SimHost::exitCodeFor(String const& status) {
  if (status == "pass" || status == "skip")
    return ExitPass;
  if (status == "fail")
    return ExitFail;
  if (status == "error" || status == "timeout")
    return ExitError;
  if (status == "setup")
    return ExitSetup;
  return ExitError;
}

ActorEntity* SimHost::actor(EntityId id) {
  if (!m_world)
    return nullptr;
  auto e = m_world->entity(id);
  return dynamic_cast<ActorEntity*>(e.get());
}

ItemPtr SimHost::makeItem(Json const& descriptor) {
  auto itemDb = Root::singleton().itemDatabase();
  if (descriptor.isType(Json::Type::String))
    return itemDb->item(ItemDescriptor(descriptor.toString(), 1), {}, m_seed);
  return itemDb->item(ItemDescriptor(descriptor), {}, m_seed);
}

bool SimHost::setTile(Vec2I const& pos, TileLayer layer, Json const& material) {
  return sbtestSetTile(m_world.get(), pos, layer, material);
}

bool SimHost::loadScenario(String& error) {
  auto assets = Root::singleton().assets();
  if (!assets->assetExists(m_scenarioPath)) {
    error = strf("scenario asset '{}' does not exist", m_scenarioPath);
    return false;
  }
  String source = String(assets->bytes(m_scenarioPath)->ptr(), assets->bytes(m_scenarioPath)->size());
  m_header = parseHeader(source);

  // Read scenario.world / scenario.player in a throwaway context, before the world exists.
  try {
    auto luaRoot = make_shared<LuaRoot>();
    LuaBaseComponent component;
    component.setLuaRoot(luaRoot);
    component.setScripts({m_scenarioPath});
    component.setAutoReInit(false);
    if (!component.init()) {
      error = strf("failed to load scenario: {}", component.error().value("unknown error"));
      return false;
    }
    auto& ctx = *component.context();
    m_worldSpec = ctx.getPath<Json>("scenario.world");
    m_playerSpec = ctx.getPath<Json>("scenario.player");
    component.uninit();
  } catch (std::exception const& e) {
    error = strf("failed to load scenario: {}", outputException(e, false));
    return false;
  }
  if (m_worldSpec.isNull())
    m_worldSpec = JsonObject{{"type", "arena"}};
  bool playerTable = m_playerSpec.isType(Json::Type::Object);
  if (!playerTable)
    m_playerSpec = JsonObject();
  m_playerSpec = m_playerSpec.set("_given", playerTable);
  if (!m_worldSpec.isType(Json::Type::Object)) {
    error = "scenario.world must be a table";
    return false;
  }
  return true;
}

void SimHost::buildArena(Json const& spec, Vec2U size) {
  int floor = spec.getInt("floor", (int)size[1] / 2 - 20);
  m_world = make_shared<WorldServer>(size, File::ephemeralFile());
  RectI all = RectI(0, 0, size[0], size[1]);
  m_world->generateRegion(all);
  m_arenaRect = all;

  auto materialDb = Root::singleton().materialDatabase();
  String materialName = spec.getString("material", "dirt");
  MaterialId material = materialDb->materialId(materialName);
  bool background = spec.getBool("background", true);
  for (int x = 0; x < (int)size[0]; ++x) {
    for (int y = 0; y < floor; ++y) {
      if (auto tile = m_world->modifyServerTile({x, y})) {
        tile->foreground = material;
        tile->foregroundMod = NoModId;
        tile->updateCollision(materialDb->materialCollisionKind(material));
        if (background)
          tile->background = material;
      }
    }
  }
  if (auto g = spec.opt("gravity")) {
    m_world->setDungeonGravity(NoDungeonId, g->toFloat());
    m_world->setDungeonGravity(ConstructionDungeonId, g->toFloat());
  }
  if (spec.contains("breathable"))
    m_world->setDungeonBreathable(NoDungeonId, spec.getBool("breathable"));
  m_spawnPoint = Vec2F(size[0] / 2.0f, floor + 2.5f);
  m_world->setPlayerStart(m_spawnPoint);
  m_world->setSpawningEnabled(!spec.getBool("noMonsters", true));
}

void SimHost::buildWorld() {
  auto& root = Root::singleton();
  auto assets = root.assets();
  auto const& spec = m_worldSpec;
  m_worldType = spec.getString("type", "arena");
  uint64_t worldSeed = spec.contains("seed") ? spec.getUInt("seed") : m_seed;

  bool spawnPointFromServer = false;

  if (m_worldType == "arena") {
    Vec2U size = spec.contains("size") ? jsonToVec2U(spec.get("size")) : Vec2U(512, 256);
    buildArena(spec, size);

  } else if (m_worldType == "dungeon") {
    String dungeon = spec.getString("dungeon");
    Vec2U size = spec.contains("size") ? jsonToVec2U(spec.get("size")) : Vec2U(1024, 512);
    JsonObject arena = spec.toObject();
    if (!arena.contains("floor"))
      arena["floor"] = (int)size[1] / 2 - 40;
    buildArena(arena, size);
    int floor = arena.get("floor").toInt();
    Vec2I pos = spec.contains("position") ? jsonToVec2I(spec.get("position")) : Vec2I(size[0] / 2, floor);
    // A few updates with the arena active so the freshly written floor has up to date collision;
    // otherwise dungeon objects that need ground anchors fail to place.
    for (int i = 0; i < 10; ++i) {
      m_world->signalRegion(*m_arenaRect);
      m_world->update(1.0f / 60.0f);
    }
    if (!m_world->placeDungeon(dungeon, pos, {}, true))
      throw StarException(strf("placeDungeon('{}') failed", dungeon));
    if (!spec.contains("spawnPoint"))
      spawnPointFromServer = true;

  } else if (m_worldType == "planet") {
    String planetType = spec.getString("planetType", "garden");
    String size = spec.getString("size", "small");
    auto params = generateTerrestrialWorldParameters(planetType, size, worldSeed);
    if (spec.contains("threatLevel"))
      params->threatLevel = spec.getFloat("threatLevel");
    auto worldTemplate = make_shared<WorldTemplate>(params, SkyParameters(), worldSeed);
    m_world = make_shared<WorldServer>(worldTemplate, File::ephemeralFile());
    m_world->setSpawningEnabled(!spec.getBool("noMonsters", false));
    spawnPointFromServer = true;

  } else if (m_worldType == "celestial") {
    auto celestialDb = make_shared<CelestialMasterDatabase>(root.toStoragePath("sbtest_universe.chunks"));
    CelestialCoordinate coordinate;
    if (spec.contains("coordinate")) {
      auto worldId = parseWorldId(spec.getString("coordinate"));
      auto celestialId = worldId.ptr<CelestialWorldId>();
      if (!celestialId)
        throw StarException(strf("'{}' is not a CelestialWorld id", spec.getString("coordinate")));
      coordinate = *celestialId;
    } else {
      // No coordinate: pick a world of the requested planetType, deterministic per seed.
      String planetType = spec.getString("planetType", "garden");
      auto found = celestialDb->findRandomWorld(200, 50, [&](CelestialCoordinate const& c) {
          auto params = celestialDb->parameters(c);
          return params && params->visitableParameters() && params->visitableParameters()->typeName == planetType;
        }, worldSeed);
      if (!found)
        throw StarException(strf("no celestial world of type '{}' found", planetType));
      coordinate = *found;
    }
    m_celestialCoordinate = printWorldId(CelestialWorldId(coordinate));
    auto worldTemplate = make_shared<WorldTemplate>(coordinate, celestialDb);
    m_world = make_shared<WorldServer>(worldTemplate, File::ephemeralFile());
    m_world->setSpawningEnabled(!spec.getBool("noMonsters", false));
    spawnPointFromServer = true;

  } else if (m_worldType == "instance") {
    String name = spec.getString("name");
    Json worldConfig = assets->json("/instance_worlds.config").get(name);
    uint64_t instanceSeed = worldConfig.contains("seed") ? worldConfig.getUInt("seed") : worldSeed;
    String type = worldConfig.getString("type");
    VisitableWorldParametersPtr params;
    if (type.equalsIgnoreCase("Terrestrial"))
      params = generateTerrestrialWorldParameters(worldConfig.getString("planetType"), worldConfig.getString("planetSize"), instanceSeed);
    else if (type.equalsIgnoreCase("Asteroids"))
      params = generateAsteroidsWorldParameters(instanceSeed);
    else if (type.equalsIgnoreCase("FloatingDungeon"))
      params = generateFloatingDungeonWorldParameters(worldConfig.getString("dungeonWorld"));
    else
      throw StarException(strf("unknown instance world type '{}'", type));
    if (spec.contains("level"))
      params->threatLevel = spec.getFloat("level");
    if (worldConfig.contains("beamUpRule"))
      params->beamUpRule = BeamUpRuleNames.getLeft(worldConfig.getString("beamUpRule"));
    params->disableDeathDrops = worldConfig.getBool("disableDeathDrops", false);
    auto worldTemplate = make_shared<WorldTemplate>(params, SkyParameters(worldConfig.get("skyParameters", Json())), instanceSeed);
    m_world = make_shared<WorldServer>(worldTemplate, File::ephemeralFile());
    for (auto const& p : worldConfig.get("worldProperties", JsonObject{}).iterateObject())
      m_world->setProperty(p.first, p.second);
    m_world->setProperty("ephemeral", true);
    bool spawning = worldConfig.getBool("spawningEnabled", true);
    if (spec.contains("noMonsters"))
      spawning = !spec.getBool("noMonsters");
    m_world->setSpawningEnabled(spawning);
    for (auto flagAction : m_world->universeSettings()->currentFlagActionsForInstanceWorld(name)) {
      if (auto a = flagAction.ptr<PlaceDungeonFlagAction>())
        m_world->placeDungeon(a->dungeonId, a->targetPosition, 0);
    }
    spawnPointFromServer = true;

  } else if (m_worldType == "ship") {
    String species = spec.getString("species", "human");
    unsigned tier = spec.getUInt("tier", 0);
    auto ships = assets->json("/universe_server.config:speciesShips").get(species);
    String structurePath = ships.get(std::min<size_t>(tier, ships.size() - 1)).toString();
    auto structure = WorldStructure(structurePath);
    Vec2U worldSize(2048, 2048);
    if (auto s = structure.configValue("worldSize"))
      worldSize = jsonToVec2U(s);
    m_world = make_shared<WorldServer>(worldSize, File::ephemeralFile());
    structure = m_world->setCentralStructure(structure);
    m_world->setSpawningEnabled(false);
    m_world->setProperty("invinciblePlayers", true);
    m_world->setProperty("ship.level", tier);
    m_world->setProperty("ship.species", species);
    m_world->setProperty("ship.fuel", 0);
    m_world->setProperty("ship.epoch", Time::timeSinceEpoch());
    spawnPointFromServer = true;

  } else {
    throw StarException(strf("unknown world type '{}' (arena|planet|celestial|instance|ship|dungeon)", m_worldType));
  }

  m_world->setWorldId(strf("sbtest:{}", m_worldType));
  m_world->setFidelity(WorldServerFidelity::High);

  if (spec.contains("spawnPoint")) {
    m_spawnPoint = jsonToVec2F(spec.get("spawnPoint"));
    m_world->setPlayerStart(m_spawnPoint);
  } else if (spawnPointFromServer) {
    // Ask the server where a player would spawn: add a temporary client and
    // read the WorldStart packet (this runs the normal findPlayerStart logic
    // and generates the spawn region).
    ConnectionId probe = MinClientConnectionId + 100;
    m_world->addClient(probe, SpawnTarget(), true, true);
    for (auto const& packet : m_world->getOutgoingPackets(probe)) {
      if (auto start = as<WorldStartPacket>(packet))
        m_spawnPoint = start->playerStart;
    }
    m_world->removeClient(probe);
  }

  if (spec.contains("timeOfDay")) {
    auto sky = m_world->sky();
    double dayLength = sky->dayLength();
    if (dayLength > 0)
      sky->setEpochTime(std::floor(sky->epochTime() / dayLength) * dayLength + spec.getDouble("timeOfDay") * dayLength);
  }
  if (spec.contains("weather") && !truthy(spec.get("weather"), true)) {
    sbtestForceWeather(m_world.get(), "clear"); // weather=false: none, in every domain
  } else if (spec.optString("weather")) {
    sbtestForceWeather(m_world.get(), spec.getString("weather"));
  }

  RectI spawnRegion = RectI::withCenter(Vec2I::floor(m_spawnPoint), Vec2I(200, 120));
  m_world->generateRegion(spawnRegion);
  m_keepAliveRegions.append(spawnRegion);
}

void SimHost::createPlayer() {
  auto& root = Root::singleton();
  m_player = root.playerFactory()->create();
  String species = m_playerSpec.getString("species", "human");
  try {
    auto result = root.speciesDatabase()->generateHumanoid(species, (int64_t)m_seed);
    m_player->setIdentity(result.identity);
  } catch (std::exception const& e) {
    Logger::warn("[sbtest] could not generate humanoid for species '{}': {}", species, outputException(e, false));
  }
  m_player->setModeType(PlayerModeNames.getLeft(m_playerSpec.getString("mode", "casual")));
  m_player->finalizeCreation();
  m_player->setAdmin(m_playerSpec.getBool("admin", false));
  // Player scripts (player.serverUuid(), quests) expect a client context; give
  // it a standalone one (no UniverseClient behind it).
  m_player->setClientContext(make_shared<ClientContext>(Uuid(), m_player->uuid(), Uuid()));
  // player.recordEvent() needs a Statistics object (normally owned by the client).
  m_player->setStatistics(make_shared<Statistics>(root.toStoragePath("sbtest_statistics")));
  m_world->addEntity(m_player);
  Vec2F pos = m_playerSpec.contains("position") ? jsonToVec2F(m_playerSpec.get("position")) : m_spawnPoint;
  m_player->moveTo(pos);
  for (auto const& tech : m_playerSpec.getArray("techs", {})) {
    m_player->techs()->makeAvailable(tech.toString());
    m_player->techs()->enable(tech.toString());
    m_player->techs()->equip(tech.toString());
  }
  for (auto const& item : m_playerSpec.getArray("items", {}))
    m_player->giveItem(makeItem(item));
}

void SimHost::setupObserver() {
  m_observerState = make_unique<WorldClientState>();
  m_world->addClient(ObserverConnectionId, SpawnTargetPosition(m_spawnPoint), true, true);
  m_world->getOutgoingPackets(ObserverConnectionId);
  // The server ignores client packets until the world start is acknowledged.
  m_world->handleIncomingPackets(ObserverConnectionId, {make_shared<WorldStartAcknowledgePacket>()});
  m_observer = true;
  updateObserver();
}

void SimHost::updateObserver() {
  if (!m_observer)
    return;
  Vec2F center = m_spawnPoint;
  if (m_player && m_player->inWorld()) {
    center = m_player->position();
    m_observerState->setPlayer(m_player->entityId());
  } else {
    m_observerState->setPlayer(NullEntityId);
  }
  // roughly the visible area of a 1920x1080 client at zoom 2
  m_observerState->setWindow(RectI::withCenter(Vec2I::floor(center), Vec2I(120, 68)));
  m_world->handleIncomingPackets(ObserverConnectionId, {make_shared<WorldClientStateUpdatePacket>(m_observerState->writeDelta())});
}

void SimHost::keepAlive() {
  for (auto const& r : m_keepAliveRegions)
    m_world->signalRegion(r);
  if (m_arenaRect) {
    m_world->signalRegion(*m_arenaRect);
    return;
  }
  // Keep the area around entities the scenario spawned (testing.trackEntity,
  // called by sbtest_world.lua spawn helpers) alive so they never get unloaded
  // mid-test. Naturally spawned entities are not tracked, otherwise the active
  // area would keep growing with every wandering monster.
  List<EntityId> dead;
  for (auto id : m_trackedEntities) {
    if (auto e = m_world->entity(id))
      m_world->signalRegion(RectI::withCenter(Vec2I::floor(e->position()), Vec2I(64, 64)));
    else
      dead.append(id);
  }
  for (auto id : dead)
    m_trackedEntities.remove(id);
  if (m_player && m_player->inWorld())
    m_world->signalRegion(RectI::withCenter(Vec2I::floor(m_player->position()), Vec2I(160, 100)));
}

void SimHost::applyPlayerControls() {
  if (!m_player || !m_player->inWorld())
    return;
  // A fresh character gets the species tutorial quest, whose script suppresses
  // running (quests/scripts/tutorial/protectorate.lua). Unless the scenario
  // asks for quests (scenario.player.quests = true), mark every quest complete
  // as soon as it appears, like a character past the tutorial.
  if (!m_playerSpec.getBool("quests", false)) {
    for (auto const& q : m_player->questManager()->quests().values()) {
      if (q->state() != QuestState::Complete && q->state() != QuestState::Failed)
        q->complete();
    }
  }
  auto& c = m_control;
  // The aim position decides facing; moving away from the aim walks backwards
  // (slower, no running). Without an explicit aim, aim 10 tiles ahead in the
  // direction of movement like a player looking where they go.
  if (c.aim) {
    m_player->aim(*c.aim);
  } else {
    float dir = c.ticks > 0 && (c.left != c.right) ? (c.right ? 1.0f : -1.0f)
                                                  : (m_player->facingDirection() == Direction::Right ? 1.0f : -1.0f);
    m_player->aim(m_player->position() + Vec2F(10.0f * dir, 0.0f));
  }
  if (c.ticks > 0) {
    m_player->setShifting(c.walk);
    if (c.left) m_player->moveLeft();
    if (c.right) m_player->moveRight();
    if (c.up) m_player->moveUp();
    if (c.down) m_player->moveDown();
    if (c.jump) m_player->jump();
    if (c.special) m_player->special(c.special);
    if (c.primary && !c.firingPrimary) {
      m_player->beginPrimaryFire();
      c.firingPrimary = true;
    }
    if (c.alt && !c.firingAlt) {
      m_player->beginAltFire();
      c.firingAlt = true;
    }
    if (--c.ticks == 0) {
      // release everything when the control window ends
      if (c.firingPrimary)
        m_player->endPrimaryFire();
      if (c.firingAlt)
        m_player->endAltFire();
      m_player->setShifting(false);
      c = PlayerControlState{0, false, false, false, false, false, false, false, false, 0, c.aim, false, false};
    }
  }
}

LuaCallbacks SimHost::makeTestingCallbacks() {
  LuaCallbacks callbacks;

  callbacks.registerCallback("config", [this]() -> Json {
    return JsonObject{
      {"scenario", m_scenarioPath},
      {"seed", m_seed},
      {"params", m_params},
      {"outDir", m_outDir},
      {"timeout", m_timeout},
      {"host", "sim"},
      {"player", (bool)m_player},
      {"world", m_worldSpec},
      {"header", m_header}
    };
  });
  callbacks.registerCallback("report", [this](Json const& event) { onEvent(event); });
  callbacks.registerCallback("finish", [this](Json const& result) { onFinish(result); });
  callbacks.registerCallback("wallClock", []() -> double { return wallClock(); });

  callbacks.registerCallback("worldInfo", [this]() -> Json {
    auto size = m_world->geometry().size();
    JsonObject info{
      {"type", m_worldType},
      {"size", JsonArray{size[0], size[1]}},
      {"spawnPoint", jsonFromVec2F(m_spawnPoint)},
      {"buildSeconds", m_worldBuildSeconds},
      {"seed", m_seed},
      {"timeOfDay", m_world->timeOfDay()},
      {"dayLength", m_world->dayLength()},
      {"gravity", m_world->gravity(m_spawnPoint)},
      {"threatLevel", m_world->threatLevel()},
      {"ticks", m_ticks}
    };
    if (m_worldSpec.contains("floor"))
      info["floor"] = m_worldSpec.get("floor");
    else if (m_arenaRect)
      info["floor"] = (int)std::floor(m_spawnPoint[1] - 2.5f);
    if (m_world->worldTemplate()) {
      if (auto params = m_world->worldTemplate()->worldParameters())
        info["worldParameters"] = diskStoreVisitableWorldParameters(params);
    }
    if (m_player && m_player->inWorld())
      info["playerId"] = m_player->entityId();
    if (!m_celestialCoordinate.empty())
      info["coordinate"] = m_celestialCoordinate;
    return info;
  });

  callbacks.registerCallback("trackEntity", [this](EntityId id) {
    m_trackedEntities.add(id);
  });

  callbacks.registerCallback("keepAlive", [this](RectI rect) {
    m_keepAliveRegions.append(rect);
    m_world->generateRegion(rect);
  });

  // ---- player helpers ----------------------------------------------------
  callbacks.registerCallback("playerId", [this]() -> Maybe<EntityId> {
    if (m_player && m_player->inWorld())
      return m_player->entityId();
    return {};
  });

  callbacks.registerCallback("playerGive", [this](Json descriptor) -> bool {
    if (!m_player)
      return false;
    auto item = makeItem(descriptor);
    if (!item)
      return false;
    m_player->giveItem(item);
    return true;
  });

  callbacks.registerCallback("playerEquip", [this](String slot, Json descriptor) -> bool {
    if (!m_player)
      return false;
    auto inv = m_player->inventory();
    ItemPtr item = descriptor.isNull() ? ItemPtr() : makeItem(descriptor);
    if (slot == "primary" || slot == "alt") {
      if (!item)
        return false;
      // put the item into the first bag slot it fits, link it to custom bar 0
      auto overflow = inv->addToBags(item);
      if (overflow && overflow->count() == item->count())
        return false;
      Maybe<InventorySlot> found;
      inv->forEveryItem([&](InventorySlot const& s, ItemPtr const& i) {
        if (!found && i == item && s.is<BagSlot>())
          found = s;
      });
      if (!found)
        return false;
      if (slot == "primary")
        inv->setCustomBarPrimarySlot(0, found);
      else
        inv->setCustomBarSecondarySlot(0, found);
      inv->selectActionBarLocation(SelectedActionBarLocation(CustomBarIndex(0)));
      return true;
    }
    if (slot == "swap") {
      inv->setSwapSlotItem(item);
      return true;
    }
    if (!EquipmentSlotNames.hasRightValue(slot))
      throw StarException(strf("unknown equip slot '{}' (primary|alt|swap|{})", slot, StringList(EquipmentSlotNames.rightValues()).join("|")));
    return inv->setItem(EquipmentSlotNames.getLeft(slot), item);
  });

  callbacks.registerCallback("playerEquipTech", [this](String tech) -> bool {
    if (!m_player)
      return false;
    m_player->techs()->makeAvailable(tech);
    m_player->techs()->enable(tech);
    m_player->techs()->equip(tech);
    return true;
  });

  callbacks.registerCallback("playerSetPosition", [this](Vec2F pos) -> bool {
    if (!m_player || !m_player->inWorld())
      return false;
    m_player->moveTo(pos);
    m_player->movementController()->setVelocity(Vec2F());
    return true;
  });

  callbacks.registerCallback("playerAim", [this](Vec2F pos) {
    m_control.aim = pos;
  });

  // controls: {left,right,up,down,jump,walk,primary,alt,special,aim={x,y}}, ticks
  callbacks.registerCallback("playerControl", [this](Json controls, Maybe<int> ticks) -> bool {
    if (!m_player)
      return false;
    auto aim = m_control.aim;
    if (m_control.firingPrimary)
      m_player->endPrimaryFire();
    if (m_control.firingAlt)
      m_player->endAltFire();
    m_control = PlayerControlState();
    m_control.aim = aim;
    m_control.ticks = ticks.value(1);
    m_control.left = controls.getBool("left", false);
    m_control.right = controls.getBool("right", false);
    m_control.up = controls.getBool("up", false);
    m_control.down = controls.getBool("down", false);
    m_control.jump = controls.getBool("jump", false);
    m_control.walk = controls.getBool("walk", false);
    m_control.primary = controls.getBool("primary", false);
    m_control.alt = controls.getBool("alt", false);
    m_control.special = controls.getInt("special", 0);
    if (controls.contains("aim"))
      m_control.aim = jsonToVec2F(controls.get("aim"));
    return true;
  });

  callbacks.registerCallback("playerControlTicksLeft", [this]() -> int { return m_control.ticks; });

  callbacks.registerCallback("playerInfo", [this]() -> Json {
    if (!m_player)
      return Json();
    auto mc = m_player->movementController();
    JsonObject info{
      {"inWorld", m_player->inWorld()},
      {"dead", m_player->isDead()},
      {"position", jsonFromVec2F(m_player->position())},
      {"velocity", jsonFromVec2F(mc->velocity())},
      {"onGround", mc->onGround()},
      {"running", mc->running()},
      {"shifting", m_player->shifting()},
      {"walking", mc->walking()},
      {"jumping", mc->jumping()},
      {"movementParameters", mc->baseParameters().toJson()},
      {"movementModifiers", mc->baseModifiers().toJson()},
      {"liquidPercentage", mc->liquidPercentage()},
      {"facing", DirectionNames.getRight(m_player->facingDirection())},
      {"health", m_player->statusController()->resource("health")},
      {"maxHealth", m_player->statusController()->resourceMax("health").value(0)},
      {"energy", m_player->statusController()->resource("energy")},
      {"species", m_player->species()}
    };
    if (m_player->inWorld())
      info["id"] = m_player->entityId();
    auto inv = m_player->inventory();
    if (auto i = inv->primaryHeldItem())
      info["primaryItem"] = i->name();
    if (auto i = inv->secondaryHeldItem())
      info["altItem"] = i->name();
    JsonArray techs;
    for (auto const& t : m_player->techs()->equippedTechs())
      techs.append(t.second);
    info["techs"] = techs;
    return info;
  });


  // World-level helpers shared with the client tier's world bridge
  // (source/game/scripting/StarSbtestWorldCallbacks). Sim-specific versions
  // registered above (worldInfo, trackEntity, keepAlive) take precedence.
  auto shared = makeSbtestWorldCallbacks([this]() -> WorldServer* { return m_world.get(); });
  for (auto const& name : callbacks.callbacks().keys())
    shared.removeCallback(name);
  callbacks.merge(shared);
  return callbacks;
}

void SimHost::onEvent(Json const& event) {
  MutexLocker locker(m_resultMutex);
  String type = event.getString("type", "");
  if (type == "check")
    m_checks.append(JsonObject{{"name", event.get("name", "")}, {"ok", event.getBool("ok", false)}, {"msg", event.get("msg", "")}, {"tick", event.get("tick", 0)}});
  else if (type == "metric")
    m_metrics[event.getString("name", "metric")] = event.get("value", Json());
  else if (type == "log")
    m_logs.append(event.get("msg", ""));
  else if (type == "artifact")
    m_artifacts.append(JsonObject{{"type", event.get("kind", "")}, {"name", event.get("name", "")}, {"path", event.get("path", "")}});
  if (m_events) {
    JsonObject e = event.toObject();
    e["wall"] = wallClock() - m_startWall;
    String line = Json(e).printJson(0, true) + "\n";
    m_events->write(line.utf8Ptr(), line.utf8Size());
  }
}

void SimHost::onFinish(Json const& result) {
  MutexLocker locker(m_resultMutex);
  if (m_finished)
    return;
  m_finished = true;
  m_result = result;
}

Json SimHost::synthesizeResult(String const& status, String const& error) {
  MutexLocker locker(m_resultMutex);
  return JsonObject{
    {"scenario", m_scenarioPath},
    {"id", m_scenarioPath.replace("/sbtest/scenarios/", "").replace(".lua", "")},
    {"host", "sim"},
    {"status", status},
    {"seed", m_seed},
    {"ticks", m_ticks},
    {"wallSeconds", wallClock() - m_startWall},
    {"checks", m_checks},
    {"metrics", m_metrics},
    {"artifacts", m_artifacts},
    {"log", m_logs},
    {"error", error}
  };
}

int SimHost::writeResult(Json result) {
  if (m_resultWritten.exchange(true))
    return exitCodeFor(result.getString("status", "error"));
  JsonObject r = result.toObject();
  JsonObject metrics = r.value("metrics", JsonObject()).optObject().value(JsonObject());
  List<double> tickMs;
  {
    MutexLocker locker(m_resultMutex);
    tickMs = m_tickMs;
  }
  if (!tickMs.empty()) {
    double sum = 0, mx = 0;
    for (auto v : tickMs) {
      sum += v;
      mx = std::max(mx, v);
    }
    metrics["tick_ms_avg"] = sum / tickMs.size();
    metrics["tick_ms_p95"] = percentile(tickMs, 0.95);
    metrics["tick_ms_median"] = percentile(tickMs, 0.5);
    metrics["tick_ms_max"] = mx;
    // realtime factor of the world simulation alone (excludes scenario Lua and asset loading)
    if (sum > 0)
      metrics["tick_speedup"] = (tickMs.size() * (1000.0 / 60.0)) / sum;
  }
  metrics["world_build_seconds"] = m_worldBuildSeconds;
  metrics["entity_count_max"] = m_entityMax;
  double wall = r.value("wallSeconds", 0.0).toDouble();
  uint64_t ticks = r.value("ticks", m_ticks).toUInt();
  if (wall > 0 && ticks > 0)
    metrics["sim_speedup"] = (ticks / 60.0) / wall;
  r["metrics"] = metrics;
  r["scenario"] = r.value("scenario", m_scenarioPath);
  r["host"] = "sim";
  r["seed"] = m_seed;
  if (!r.contains("error"))
    r["error"] = Json();
  auto sink = captureSink();
  r["engineLog"] = JsonObject{
    {"errors", sink->errors()},
    {"warnings", sink->warnings()},
    {"path", "starbound.log"},
    {"firstErrors", jsonFromStringList(sink->firstErrors().slice(0, 10))},
    {"rootLoad", JsonObject{{"errors", m_rootErrors}, {"warnings", m_rootWarnings}}}
  };
  r["world"] = JsonObject{{"type", m_worldType}, {"spec", m_worldSpec}, {"spawnPoint", jsonFromVec2F(m_spawnPoint)}, {"player", (bool)m_player}};
  String status = r.value("status", "error").toString();
  try {
    writeJsonFile(r, File::relativeTo(m_outDir, "result.json"));
  } catch (std::exception const& e) {
    coutf("sim: could not write result.json: {}\n", outputException(e, false));
  }
  size_t failedChecks = 0;
  for (auto const& c : r.value("checks", JsonArray()).iterateArray())
    if (!c.getBool("ok", false))
      ++failedChecks;
  coutf("sim: {} {} ticks={} wall={:.2f}s speedup={:.1f}x failedChecks={}{}\n", r.value("id", m_scenarioPath).toString(), status, ticks, wall,
      metrics.value("sim_speedup", 0.0).toDouble(), failedChecks,
      r.get("error").isNull() ? String() : strf("\n  error: {}", oneLine(r.get("error").repr(), 2000)));
  return exitCodeFor(status);
}

int SimHost::run(ToolArgs const& args) {
  m_args = args;
  m_startWall = wallClock();

  if (!args.opt("scenario") || !args.opt("out")) {
    coutf("usage: sbtest_tool sim -bootconfig B --scenario PATH --out DIR [--seed N] [--param k=v ...] [--timeout TICKS] [--realtime] [--wall-timeout SECONDS]\n");
    return ExitSetup;
  }
  m_scenarioPath = resolveScenarioPath(*args.opt("scenario"));
  m_outDir = *args.opt("out");
  m_realtime = args.has("realtime");
  try {
    if (auto s = args.opt("seed"))
      m_seed = lexicalCast<uint64_t>(*s);
    for (auto const& p : args.optAll("param")) {
      auto eq = p.find('=');
      if (eq == NPos)
        m_params[p] = true;
      else
        m_params[p.substr(0, eq)] = parseParamValue(p.substr(eq + 1));
    }
    File::makeDirectoryRecursive(m_outDir);
    m_events = File::open(File::relativeTo(m_outDir, "events.jsonl"), IOMode::Write | IOMode::Truncate);
  } catch (std::exception const& e) {
    coutf("sim: setup error: {}\n", outputException(e, false));
    return ExitSetup;
  }

  try {
    m_root = makeRoot(args);
  } catch (std::exception const& e) {
    writeResult(synthesizeResult("error", strf("setup: root failed to load: {}", outputException(e, false))));
    return ExitSetup;
  }
  auto sink = captureSink();
  m_rootErrors = sink->errors();
  m_rootWarnings = sink->warnings();
  sink->resetCounts();

  String error;
  if (!loadScenario(error))
    return writeResult(synthesizeResult("error", error));

  m_timeout = 3600;
  if (auto t = m_header.ptr("timeout"))
    m_timeout = lexicalCast<unsigned>(t->toString());
  if (auto t = args.opt("timeout"))
    m_timeout = lexicalCast<unsigned>(*t);
  m_wantPlayer = truthy(m_header.value("player", Json()), false) || m_playerSpec.getBool("_given", false);

  // Watchdog: a hard wall clock limit so a hung engine call still produces a result.
  double wallLimit = args.opt("wall-timeout") ? lexicalCast<double>(*args.opt("wall-timeout"))
                   : m_header.contains("wallTimeout") ? lexicalCast<double>(m_header.get("wallTimeout").toString())
                                               : std::max(120.0, m_timeout / 60.0 * (m_realtime ? 2.0 : 1.0) + 120.0);
  auto watchdog = Thread::invoke("sbtest watchdog", [this, wallLimit]() {
    while (!m_resultWritten) {
      if (wallClock() - m_startWall > wallLimit) {
        writeResult(synthesizeResult("timeout", strf("wall clock limit of {:.0f}s exceeded (engine hang?) at tick {}", wallLimit, m_ticks)));
        std::_Exit(ExitError);
      }
      Thread::sleep(200);
    }
  });

  int exitCode = ExitError;
  try {
    double buildStart = wallClock();
    try {
      buildWorld();
      if (m_wantPlayer)
        createPlayer();
      bool observer = m_wantPlayer || m_worldSpec.getBool("observer", false)
          || (m_worldType != "arena" && m_worldType != "dungeon" && !m_worldSpec.getBool("noMonsters", m_worldType == "ship"));
      if (m_worldSpec.contains("observer"))
        observer = m_worldSpec.getBool("observer");
      if (observer)
        setupObserver();
    } catch (std::exception const& e) {
      m_worldBuildSeconds = wallClock() - buildStart;
      writeResult(synthesizeResult("error", strf("setup: world failed to build: {}", outputException(e, true))));
      m_world.reset();
      watchdog.finish();
      return ExitSetup;
    }
    m_worldBuildSeconds = wallClock() - buildStart;
    onEvent(JsonObject{{"type", "host"}, {"msg", "world built"}, {"worldType", m_worldType}, {"seconds", m_worldBuildSeconds},
        {"spawnPoint", jsonFromVec2F(m_spawnPoint)}, {"tick", 0}});

    m_script = make_shared<WorldServer::ScriptComponent>();
    m_script->setScripts({"/sbtest/lua/sim_host.lua"});
    m_script->addCallbacks("testing", makeTestingCallbacks());
    if (m_player)
      m_script->addCallbacks("player", LuaBindings::makePlayerCallbacks(m_player.get()));
    m_script->setAutoReInit(false);
    m_script->init(m_world.get());
    if (m_script->error())
      throw StarException(strf("sim_host init failed: {}", *m_script->error()));

    float const dt = 1.0f / 60.0f;
    uint64_t hardLimit = (uint64_t)m_timeout + 600;
    double nextRealtime = Time::monotonicTime();
    while (true) {
      {
        MutexLocker locker(m_resultMutex);
        if (m_finished)
          break;
      }
      applyPlayerControls();
      updateObserver();
      double t0 = Time::monotonicTime();
      m_world->update(dt);
      {
        MutexLocker locker(m_resultMutex);
        m_tickMs.append((Time::monotonicTime() - t0) * 1000.0);
      }
      if (m_observer)
        m_world->getOutgoingPackets(ObserverConnectionId);
      if (m_ticks % 10 == 0)
        keepAlive();
      ++m_ticks;
      if (m_ticks % 30 == 1)
        m_entityMax = std::max(m_entityMax, m_world->entityIds().size());

      m_script->update(m_script->updateDt(dt));
      if (m_script->error()) {
        MutexLocker locker(m_resultMutex);
        if (!m_finished) {
          locker.unlock();
          onFinish(synthesizeResult("error", strf("sim host script error: {}", *m_script->error())));
        }
        break;
      }
      if (m_ticks > hardLimit) {
        onFinish(synthesizeResult("timeout", strf("host hard tick limit {} reached (scenario did not finish)", hardLimit)));
        break;
      }
      if (m_realtime) {
        nextRealtime += dt;
        double now = Time::monotonicTime();
        if (nextRealtime > now)
          Thread::sleepPrecise((int64_t)((nextRealtime - now) * 1000));
        else
          nextRealtime = now;
      }
    }

    Json result;
    {
      MutexLocker locker(m_resultMutex);
      result = m_result;
    }
    exitCode = writeResult(result);
  } catch (std::exception const& e) {
    exitCode = writeResult(synthesizeResult("error", strf("exception in sim host: {}", outputException(e, true))));
  }

  watchdog.finish();
  try {
    if (m_script)
      m_script->uninit();
    m_script.reset();
    if (m_player && m_player->inWorld() && m_world)
      m_world->removeEntity(m_player->entityId(), false);
    m_world.reset();
  } catch (std::exception const& e) {
    Logger::error("[sbtest] exception during teardown: {}", outputException(e, false));
  }
  return exitCode;
}

int runSim(ToolArgs const& args) {
  SimHost host;
  return host.run(args);
}

}
}
