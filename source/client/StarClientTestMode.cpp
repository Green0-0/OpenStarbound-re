#include "StarClientTestMode.hpp"
#include "StarSbtestWorldCallbacks.hpp"
#include "StarClientApplication.hpp"
#include "StarJsonExtra.hpp"
#include "StarFile.hpp"
#include "StarRoot.hpp"
#include "StarAssets.hpp"
#include "StarConfiguration.hpp"
#include "StarPlayer.hpp"
#include "StarPlayerFactory.hpp"
#include "StarPlayerStorage.hpp"
#include "StarPlayerLog.hpp"
#include "StarPlayerInventory.hpp"
#include "StarItemDatabase.hpp"
#include "StarSpeciesDatabase.hpp"
#include "StarWorldClient.hpp"
#include "StarWorldServer.hpp"
#include "StarUniverseServer.hpp"
#include "StarUniverseClient.hpp"
#include "StarClientContext.hpp"
#include "StarCelestialCoordinate.hpp"
#include "StarPlayerLuaBindings.hpp"
#include "StarStatusControllerLuaBindings.hpp"
#include "StarStatusController.hpp"
#include "StarMainInterface.hpp"
#include "StarWorldPainter.hpp"
#include "StarTime.hpp"
#include "StarRandom.hpp"

#include <cstdlib>
#include <unistd.h>

namespace Star {

// Exit codes, DESIGN.md section 8.
static int exitCodeForStatus(String const& status) {
  if (status == "pass" || status == "skip")
    return 0;
  if (status == "fail")
    return 1;
  return 2;
}

void ClientTestMode::CountingLogSink::log(char const*, LogLevel level) {
  if (level == LogLevel::Error)
    ++errors;
  else if (level == LogLevel::Warn)
    ++warnings;
}

Maybe<String> ClientTestMode::configPathFromEnvironment() {
  if (char const* path = getenv("SBTEST_CLIENT_CONFIG")) {
    if (path[0] != '\0')
      return String(path);
  }
  return {};
}

ClientTestMode::ClientTestMode(ClientApplication* app, String const& configPath)
  : m_app(app), m_configPath(configPath) {
  m_startMicros = Time::monotonicMicroseconds();
  try {
    m_config = Json::parseJson(File::readFileString(configPath));
    if (!m_config.isType(Json::Type::Object))
      throw StarException("config root is not a JSON object");
  } catch (std::exception const& e) {
    m_configError = (String)strf("cannot read SBTEST_CLIENT_CONFIG '{}': {}", configPath, outputException(e, false));
    m_config = JsonObject();
  }

  m_outDir = m_config.getString("outDir", "");
  if (m_outDir.empty())
    m_outDir = File::relativeTo(File::fullPath(File::dirName(configPath)), "sbtest-client-out");
  try {
    File::makeDirectoryRecursive(m_outDir);
  } catch (...) {}

  // The SDL platform creates the window after startup(); tell it the size.
  Vec2U windowSize = Vec2U(1280, 720);
  if (auto ws = m_config.opt("windowSize"))
    windowSize = jsonToVec2U(*ws);
  setenv("SBTEST_WINDOW_SIZE", strf("{}x{}", windowSize[0], windowSize[1]).c_str(), 1);

  float timeoutTicks = m_config.getFloat("timeout", 3600);
  // Wall-clock budget: boot + world load + the scenario at real time, with
  // generous slack. Overridable with "wallTimeout" (seconds).
  m_wallTimeout = m_config.getDouble("wallTimeout", 120.0 + (timeoutTicks / 60.0) * 3.0);
  m_settleTarget = m_config.getInt("settleFrames", 60);

  m_logSink = make_shared<CountingLogSink>();
  m_logSink->setLevel(LogLevel::Warn);
  Logger::addSink(m_logSink);

  // Fresh events file for this run.
  try {
    File::writeFile(String(), File::relativeTo(m_outDir, "events.jsonl"));
  } catch (...) {}

  startWatchdog();
}

ClientTestMode::~ClientTestMode() {
  m_stopWatchdog = true;
  if (m_watchdog.joinable())
    m_watchdog.detach();
}

char const* ClientTestMode::phaseName(Phase phase) {
  switch (phase) {
    case Phase::Boot: return "boot";
    case Phase::Title: return "title";
    case Phase::Connecting: return "connecting";
    case Phase::Warping: return "warping";
    case Phase::Settling: return "settling";
    case Phase::Running: return "running";
    case Phase::Finished: return "finished";
  }
  return "unknown";
}

double ClientTestMode::wallClock() const {
  return (Time::monotonicMicroseconds() - m_startMicros) / 1000000.0;
}

bool ClientTestMode::finished() const {
  return m_finished;
}

bool ClientTestMode::fastExit() const {
  return m_config.getBool("fastExit", true);
}

void ClientTestMode::startWatchdog() {
  m_watchdog = std::thread([this]() {
    while (!m_stopWatchdog) {
      std::this_thread::sleep_for(std::chrono::milliseconds(250));
      double now = wallClock();
      if (m_finished) {
        // Result is written; give shutdown 20 s, then force the exit code.
        double fw = m_finishedWall;
        if (fw >= 0 && now - fw > 20.0) {
          Logger::warn("[sbtest] shutdown took too long, forcing exit");
          _exit(m_exitCode);
        }
        continue;
      }
      if (now > m_wallTimeout) {
        String phase = phaseName(m_phase);
        JsonObject result{
          {"status", "timeout"},
          {"error", strf("client wall-clock watchdog fired after {:.1f}s (wallTimeout {:.1f}s) in phase '{}'; "
                         "partial checks are in events.jsonl", now, m_wallTimeout, phase)},
          {"log", JsonArray{strf("watchdog: phase={} phaseTicks={}", phase, m_phaseTicks)}}
        };
        writeResult(result, 2, false); // off-thread: no perf stats
        _exit(2);
      }
    }
  });
}

void ClientTestMode::writeJsonFile(String const& relPath, Json const& json) {
  String path = File::relativeTo(m_outDir, relPath);
  String tmp = path + ".tmp";
  File::writeFile(json.printJson(2, true), tmp);
  File::rename(tmp, path);
}

void ClientTestMode::appendEvent(Json const& event) {
  std::lock_guard<std::mutex> lock(m_resultMutex);
  try {
    auto file = File::open(File::relativeTo(m_outDir, "events.jsonl"), IOMode::Write | IOMode::Append);
    String line = event.printJson(0, true) + "\n";
    file->writeFull(line.utf8Ptr(), line.utf8Size());
    file->close();
  } catch (std::exception const& e) {
    Logger::error("[sbtest] cannot append event: {}", outputException(e, false));
  }
}

// Fills in the host-owned fields of a result and writes result.json once.
void ClientTestMode::writeResult(Json result, int exitCode, bool includePerf) {
  std::lock_guard<std::mutex> lock(m_resultMutex);
  if (m_finished)
    return;

  JsonObject r = result.isType(Json::Type::Object) ? result.toObject() : JsonObject();
  String scenario = m_config.getString("scenario", "");
  if (!r.contains("scenario") || r["scenario"].isNull())
    r["scenario"] = scenario;
  if (!r.contains("id") || r["id"].isNull()) {
    String id = scenario;
    if (id.beginsWith("/sbtest/scenarios/"))
      id = id.substr(18);
    if (id.endsWith(".lua"))
      id = id.substr(0, id.size() - 4);
    r["id"] = id;
  }
  r["host"] = "client";
  if (!r.contains("seed") || r["seed"].isNull())
    r["seed"] = m_config.get("seed", Json());
  if (!r.contains("checks")) {
    // Host-generated result (watchdog, client error, early shutdown): rebuild
    // what the scenario reported so far from events.jsonl.
    JsonArray checks, artifacts, log;
    JsonObject metrics;
    try {
      for (auto const& line : File::readFileString(File::relativeTo(m_outDir, "events.jsonl")).splitLines()) {
        if (line.trim().empty())
          continue;
        Json e = Json::parseJson(line);
        String type = e.getString("type", "");
        if (type == "check")
          checks.append(JsonObject{{"name", e.get("name", "")}, {"ok", e.get("ok", false)}, {"msg", e.get("msg", "")}, {"tick", e.get("tick", 0)}});
        else if (type == "metric")
          metrics[e.getString("name", "?")] = e.get("value", Json());
        else if (type == "artifact")
          artifacts.append(JsonObject{{"type", e.get("kind", "")}, {"name", e.get("name", "")}, {"path", e.get("path", "")}});
        else if (type == "log")
          log.append(e.get("msg", ""));
      }
    } catch (...) {}
    r["checks"] = checks;
    r["artifacts"] = artifacts;
    if (r.contains("log") && r["log"].isType(Json::Type::Array))
      for (auto const& l : r["log"].iterateArray())
        log.append(l);
    r["log"] = log;
    if (!r.contains("metrics"))
      r["metrics"] = metrics;
  }
  for (auto key : {"checks", "artifacts", "log"})
    if (!r.contains(key) || r[key].isNull())
      r[key] = JsonArray();
  if (!r.contains("metrics") || r["metrics"].isNull())
    r["metrics"] = JsonObject();
  if (!r.contains("ticks"))
    r["ticks"] = 0;
  if (!r.contains("wallSeconds"))
    r["wallSeconds"] = 0.0;
  if (!r.contains("error"))
    r["error"] = Json();

  String logPath = "starbound.log";
  if (auto root = Root::singletonPtr()) {
    if (auto dir = root->settings().logDirectory) {
      String full = File::relativeTo(File::fullPath(*dir), "starbound.log");
      String outFull = File::fullPath(m_outDir);
      if (!outFull.endsWith("/"))
        outFull += "/";
      logPath = full.beginsWith(outFull) ? full.substr(outFull.size()) : full;
    }
  }
  r["engineLog"] = JsonObject{{"errors", (int)m_logSink->errors}, {"warnings", (int)m_logSink->warnings}, {"path", logPath}};

  JsonObject client{
    {"phase", phaseName(m_phase)},
    {"processWallSeconds", wallClock()},
    {"bootSeconds", m_bootDoneWall >= 0 ? Json(m_bootDoneWall) : Json()},
    {"worldReadySeconds", m_worldReadyWall >= 0 ? Json(m_worldReadyWall) : Json()},
    {"startupToFirstTickSeconds", m_firstTickWall >= 0 ? Json(m_firstTickWall) : Json()},
    {"world", m_worldSpec}
  };
  if (includePerf && m_phase >= Phase::Running) {
    client["perf"] = perfStats();
  }
  r["client"] = client;

  try {
    writeJsonFile("result.json", r);
  } catch (std::exception const& e) {
    Logger::error("[sbtest] cannot write result.json: {}", outputException(e, false));
  }
  Logger::info("[sbtest] result written: status={} exit={}", r.get("status").toString(), exitCode);
  m_exitCode = exitCode;
  m_finishedWall = wallClock();
  m_finished = true;
  m_phase = Phase::Finished;
}

void ClientTestMode::requestQuit() {
  if (auto& controller = m_app->appController())
    controller->quit();
}

void ClientTestMode::setupError(String const& message) {
  Logger::error("[sbtest] setup error: {}", message);
  writeResult(JsonObject{{"status", "error"}, {"error", strf("setup error ({}): {}", phaseName(m_phase), message)}}, 3);
  requestQuit();
}

void ClientTestMode::startupFailed(String const& message) {
  Logger::error("[sbtest] startup failed: {}", message);
  writeResult(JsonObject{{"status", "error"}, {"error", strf("setup error (startup): {}", message)}}, 3);
  _exit(3);
}

void ClientTestMode::clientError(String const& message) {
  if (m_finished)
    return;
  if (m_phase == Phase::Running)
    writeResult(JsonObject{{"status", "error"}, {"error", strf("client error during scenario: {}", message)}}, 2);
  else
    setupError(strf("client error: {}", message));
  requestQuit();
}

void ClientTestMode::rootLoaded() {
  m_bootDoneWall = -1;
  auto config = m_app->m_root->configuration();
  // Deterministic, headless friendly presentation. The storage directory is a
  // per-run temp dir, so persisting these is harmless.
  Vec2U windowSize = Vec2U(1280, 720);
  if (auto ws = m_config.opt("windowSize"))
    windowSize = jsonToVec2U(*ws);
  config->set("vsync", false);
  config->set("fullscreen", false);
  config->set("borderless", false);
  config->set("maximized", false);
  config->set("windowedResolution", jsonFromVec2U(windowSize));
  config->set("zoomLevel", m_config.getFloat("zoom", 3.0f));
  config->set("interfaceScale", m_config.getFloat("interfaceScale", 0.0f));
  config->set("cameraSpeedFactor", 1.0f);
  config->set("sfxVol", 0);
  config->set("musicVol", 0);
  config->set("instrumentVol", 0);
  config->set("antiAliasing", false);
  // Hardware cursor: the cursor is not drawn into the GL frame, so it never
  // shows up in screenshots.
  config->set("hardwareCursor", true);
  config->set("controllerInput", true);
  config->set("clientIPJoinable", false);
  config->set("clientP2PJoinable", false);
  config->set("includeUGC", false);
  config->set("modsWarningShown", true);
  config->set("speechBubbles", true);
  config->set("monochromeLighting", false);
  if (auto overrides = m_config.opt("configuration")) {
    for (auto const& p : overrides->iterateObject())
      config->set(p.first, p.second);
  }
  if (m_configError)
    startupFailed(*m_configError);
  if (m_config.getString("scenario", "").empty())
    startupFailed("config has no 'scenario'");
}

void ClientTestMode::titleReached() {
  if (m_finished)
    return;
  if (m_phase != Phase::Boot) {
    // Back at the title screen after having been in game: that is an error
    // (disconnect, world failure); clientError usually got here first.
    clientError("returned to title screen");
    return;
  }
  m_bootDoneWall = wallClock();
  m_phase = Phase::Title;

  try {
    auto& root = Root::singleton();
    Json pc = m_config.get("player", JsonObject());
    String species = pc.getString("species", "human");
    auto speciesDef = root.speciesDatabase()->species(species);
    auto options = speciesDef->options();

    size_t genderChoice = 0;
    if (auto gender = pc.optString("gender")) {
      bool found = false;
      for (size_t i = 0; i < options.genderOptions.size(); ++i) {
        if (options.genderOptions[i].name.equalsIgnoreCase(*gender) || GenderNames.getRight(options.genderOptions[i].gender).equalsIgnoreCase(*gender)) {
          genderChoice = i;
          found = true;
        }
      }
      if (!found)
        throw StarException(strf("species '{}' has no gender '{}'", species, *gender));
    }

    auto choice = [&](char const* key) { return (size_t)pc.getUInt(key, 0); };
    auto results = root.speciesDatabase()->createHumanoid(pc.getString("name", "sbtest"), species, genderChoice,
        choice("bodyColor"), choice("alty"), choice("hair"), choice("heady"), choice("shirt"),
        choice("shirtColor"), choice("pants"), choice("pantsColor"), choice("personality"));

    auto player = root.playerFactory()->create();
    player->setModeType(PlayerModeNames.getLeft(pc.getString("mode", "casual")));
    player->setHumanoidParameters(results.humanoidParameters);
    player->setIdentity(results.identity);
    player->refreshHumanoidParameters();
    for (auto p : EquipmentSlotNames) {
      if (auto equipment = results.armor.maybe(p.second))
        player->inventory()->setItem(InventorySlot(p.first), root.itemDatabase()->item(ItemDescriptor(equipment.value())));
      else
        player->inventory()->consumeSlot(InventorySlot(p.first));
    }
    player->refreshEquipment();
    player->finalizeCreation();
    // Skip the intro mission and its cinematic.
    player->log()->setIntroComplete(true);

    m_app->m_playerStorage->savePlayer(player);
    m_app->m_playerStorage->moveToFront(player->uuid());
  } catch (std::exception const& e) {
    setupError(strf("cannot create fixture player: {}", outputException(e, false)));
    return;
  }

  m_phase = Phase::Connecting;
  m_phaseTicks = 0;
  m_phaseStartWall = wallClock();

  // Multiplayer: runner convention `server: {address, port}`; `connect:
  // "host:port"` is an alias.
  Maybe<String> connect = m_config.optString("connect");
  if (auto server = m_config.opt("server")) {
    if (server->isType(Json::Type::Object))
      connect = (String)strf("{}:{}", server->getString("address", "127.0.0.1"), server->getUInt("port", 21025));
  }
  if (connect) {
    String address = *connect;
    uint16_t port = 21025;
    if (auto colon = address.findLast(":"); colon != NPos) {
      port = lexicalCast<uint16_t>(address.substr(colon + 1));
      address = address.substr(0, colon);
    }
    auto lookup = HostAddressWithPort::lookup(address, port);
    if (lookup.isLeft()) {
      setupError(strf("cannot resolve connect address '{}': {}", *connect, lookup.left()));
      return;
    }
    m_app->m_pendingMultiPlayerConnection = ClientApplication::PendingMultiPlayerConnection{
      lookup.right(), m_config.getString("account", ""), m_config.getString("password", ""), false};
    m_app->changeState(ClientApplication::MainAppState::MultiPlayer);
  } else {
    m_app->changeState(ClientApplication::MainAppState::SinglePlayer);
  }
}

// ---------------------------------------------------------------------------
// World setup

Json ClientTestMode::worldSpec() const {
  return m_worldSpec;
}

Maybe<WarpToWorld> ClientTestMode::resolveWarp(Json const& spec, String& error) {
  String type = spec.getString("type", "ship");
  SpawnTarget spawn;
  if (auto sp = spec.opt("spawnPoint"))
    spawn = SpawnTargetPosition(jsonToVec2F(*sp));
  // Note: without spawnPoint a planet picks a random surface start per run.


  if (type == "ship") {
    if (spawn)
      return WarpToWorld(WorldId(), spawn);
    return {};
  } else if (type == "arena") {
    String name = spec.getString("instance", "sbtest_client_arena");
    m_targetWorldPrefix = "InstanceWorld:" + name;
    // Fixture arena: floor surface at y=500, x 3..236; start centered.
    if (!spawn && name == "sbtest_client_arena")
      spawn = SpawnTargetPosition(Vec2F(120.5f, 502.5f));
    return WarpToWorld(InstanceWorldId(name), spawn);
  } else if (type == "instance") {
    String name = spec.getString("name", "");
    if (name.empty()) {
      error = "world type 'instance' needs 'name'";
      return {};
    }
    m_targetWorldPrefix = "InstanceWorld:" + name;
    return WarpToWorld(InstanceWorldId(name), spawn);
  } else if (type == "planet") {
    // No planet generation by type on the client side: map the type to a
    // known vanilla coordinate from a fixture table (seed picks one).
    String planetType = spec.getString("planetType", "garden");
    Json table = Root::singleton().assets()->json("/sbtest/fixtures/client_planets.json");
    auto coords = table.getArray(planetType, {});
    if (coords.empty()) {
      error = strf("world type 'planet': no known coordinate for planetType '{}' in /sbtest/fixtures/client_planets.json", planetType);
      return {};
    }
    int64_t seed = spec.getInt("seed", m_config.getInt("seed", 0));
    String coord = coords.at((size_t)(((seed % (int64_t)coords.size()) + coords.size()) % coords.size())).toString();
    CelestialCoordinate c{Json(coord)};
    m_targetWorldPrefix = printWorldId(CelestialWorldId(c));
    return WarpToWorld(CelestialWorldId(c), spawn);
  } else if (type == "celestial") {
    String coord = spec.getString("coordinate", "");
    if (coord.beginsWith("CelestialWorld:"))
      coord = coord.substr(15);
    try {
      CelestialCoordinate c(coord);
      m_targetWorldPrefix = printWorldId(CelestialWorldId(c));
      return WarpToWorld(CelestialWorldId(c), spawn);
    } catch (std::exception const& e) {
      error = strf("bad celestial coordinate '{}': {}", coord, outputException(e, false));
      return {};
    }
  } else if (type == "warp") {
    // Raw warp string, e.g. "InstanceWorld:outpost" (escape hatch).
    auto action = parseWarpAction(spec.getString("warp", ""));
    if (auto w = action.ptr<WarpToWorld>()) {
      m_targetWorldPrefix = printWorldId(w->world);
      return *w;
    }
    error = "world type 'warp' needs a WarpToWorld string";
    return {};
  }
  error = strf("world type '{}' is not supported by the client host (supported: ship, arena, instance, planet, celestial, warp)", type);
  return {};
}

bool ClientTestMode::playerReady() const {
  auto& uc = m_app->m_universeClient;
  if (!uc || !uc->isConnected())
    return false;
  auto wc = uc->worldClient();
  auto player = m_app->m_player;
  return wc && wc->inWorld() && player && player->inWorld() && !player->isTeleporting() && !uc->playerWorld().empty();
}

bool ClientTestMode::atTargetWorld() const {
  if (m_targetWorldPrefix.empty())
    return true;
  return printWorldId(m_app->m_universeClient->playerWorld()).beginsWith(m_targetWorldPrefix);
}

// Server-side world tweaks for determinism (singleplayer only).
void ClientTestMode::applyWorldSettings() {
  bool weather = m_worldSpec.getBool("weather", false);
  bool noMonsters = m_worldSpec.getBool("noMonsters", true);
  auto timeOfDay = m_worldSpec.optFloat("timeOfDay");

  if (auto& server = m_app->m_universeServer) {
    auto connectionId = m_app->m_universeClient->clientContext()->connectionId();
    server->executeForClient(connectionId, [&](WorldServer* world, PlayerPtr) {
      if (!weather)
        sbtestForceWeather(world, "clear"); // every weather domain, not just "surface"
      if (noMonsters)
        world->setSpawningEnabled(false);
    });

    if (timeOfDay) {
      // Sky time is universe time modulo the world's day length (0 = mid
      // dawn). Shift the universe clock so the fraction matches, then freeze
      // both clocks so the sky does not move during the scenario.
      auto wc = m_app->m_universeClient->worldClient();
      double dayLength = wc->dayLength();
      if (dayLength > 0) {
        auto clock = server->universeClock();
        double now = clock->time();
        double target = std::floor(now / dayLength) * dayLength + (double)*timeOfDay * dayLength;
        clock->setTime(target);
        // Freezing: the app restarts the universe clock every tick
        // (UniverseServer::setPause(false)), so update() re-pins both clocks.
        if (m_worldSpec.getBool("freezeTime", true))
          m_frozenUniverseTime = target;
      }
    }
  }
}

void ClientTestMode::beginSettling() {
  m_phase = Phase::Settling;
  m_phaseTicks = 0;
  m_settleTicks = 0;
  m_worldReadyWall = wallClock();
  applyWorldSettings();
  // The server does not always honour the warp's spawn position (instance
  // worlds may place the player at their own start); the client owns the
  // player's position, so put it there explicitly.
  if (m_targetWarp) {
    if (auto pos = m_targetWarp->target.ptr<SpawnTargetPosition>()) {
      m_app->m_player->moveTo(*pos);
      Logger::info("[sbtest] moved player to spawn point {}", *pos);
    }
  }
}

void ClientTestMode::startScenario() {
  m_phase = Phase::Running;
  m_phaseTicks = 0;
  m_firstTickWall = wallClock();
  m_perfStartMicros = Time::monotonicMicroseconds();
  m_frameIntervals.clear();
  m_updateCosts.clear();
  m_renderCosts.clear();
  m_frameCount = 0;
  m_updateCount = 0;
  // Park the cursor a little to the right of the player so it faces right
  // (aim follows the cursor) instead of wherever the OS cursor happens to be.
  if (auto player = m_app->m_player) {
    Vec2F screen = m_app->m_worldPainter->camera().worldToScreen(player->position() + Vec2F(8, 0));
    m_lastMouseScreen = screen;
    m_inputQueue.append(MouseMoveEvent{Vec2F(), screen});
  }
  // Mods (e.g. FU) pop welcome windows on first join that would eat clicks.
  if (m_config.getBool("closeWindowsAtStart", true))
    m_app->m_mainInterface->paneManager()->dismissAllPanes({PaneLayer::Window, PaneLayer::ModalWindow});
  Logger::info("[sbtest] scenario starting at {:.2f}s (world ready at {:.2f}s)", m_firstTickWall, m_worldReadyWall);
  m_hostScript->invoke("sbtestClientHost.start");
  if (auto err = m_hostScript->error())
    clientError(strf("client_host start failed: {}", *err));
}

void ClientTestMode::update(float dt) {
  if (m_finished)
    return;
  if (m_frozenUniverseTime && m_app->m_universeServer) {
    m_app->m_universeServer->universeClock()->setTime(*m_frozenUniverseTime);
    std::const_pointer_cast<Clock>(m_app->m_universeClient->universeClock())->setTime(*m_frozenUniverseTime);
  }
  ++m_phaseTicks;
  auto phaseWall = wallClock() - m_phaseStartWall;

  if (m_phase == Phase::Connecting) {
    if (!playerReady()) {
      if (phaseWall > m_config.getDouble("connectTimeout", 90.0))
        setupError("player never entered a world after connecting");
      return;
    }

    // Lua host: created as soon as the player is in a world so the scenario's
    // own `scenario.world` can choose the destination.
    if (!m_hostScript) {
      m_hostScript = make_shared<HostScript>();
      m_hostScript->setLuaRoot(m_app->m_universeClient->luaRoot());
      m_hostScript->setScripts({m_config.getString("hostScript", "/sbtest/lua/client_host.lua")});
      m_hostScript->addCallbacks("testing", makeTestingCallbacks());
      m_hostScript->addCallbacks("player", LuaBindings::makePlayerCallbacks(m_app->m_player.get()));
      m_hostScript->addCallbacks("status", LuaBindings::makeStatusControllerCallbacks(m_app->m_player->statusController()));
      m_hostScript->setUpdateDelta(1);
      if (!m_hostScript->init()) {
        setupError(strf("client_host.lua failed to initialize: {}", m_hostScript->error().value("unknown error")));
        return;
      }
      if (m_finished) // scenario failed to load, sbtest already finished
        return;
      Json scenarioWorld = m_hostScript->invoke<Json>("sbtestClientHost.scenarioWorld").value(Json());
      Json spec = scenarioWorld.isType(Json::Type::Object) ? scenarioWorld : Json(JsonObject());
      if (auto configWorld = m_config.opt("world"))
        if (configWorld->isType(Json::Type::Object))
          spec = jsonMerge(spec, *configWorld);
      m_worldSpec = spec;
      Logger::info("[sbtest] world spec: {}", m_worldSpec.repr());
    }

    String error;
    m_targetWorldPrefix = "";
    m_targetWarp = resolveWarp(m_worldSpec, error);
    if (!error.empty()) {
      setupError(error);
      return;
    }
    m_phase = Phase::Warping;
    m_phaseTicks = 0;
    m_phaseStartWall = wallClock();
    m_warpSent = false;
    return;
  }

  if (m_phase == Phase::Warping) {
    if (!m_warpSent) {
      if (m_targetWarp) {
        // Animated warp: the beam-in holds the player still while the arrival
        // region streams in (a non-animated warp can drop it into unloaded
        // space and kill it). With an explicit spawn point the player is
        // placed by moveTo() on arrival, so the faster instant warp is safe.
        bool explicitSpawn = m_targetWarp->target.is<SpawnTargetPosition>();
        m_app->m_universeClient->warpPlayer(*m_targetWarp, m_config.getBool("animateWarp", !explicitSpawn), "default", false);
      }
      m_warpSent = true;
      return;
    }
    if (m_phaseTicks > 5 && playerReady() && atTargetWorld()) {
      beginSettling();
      return;
    }
    if (phaseWall > m_config.getDouble("warpTimeout", 120.0))
      setupError(strf("warp to world '{}' did not complete (player is at '{}')",
          m_targetWorldPrefix, printWorldId(m_app->m_universeClient->playerWorld())));
    return;
  }

  if (m_phase == Phase::Settling) {
    if (!playerReady())
      return;
    if (++m_settleTicks >= m_settleTarget)
      startScenario();
    return;
  }

  if (m_phase == Phase::Running) {
    ++m_updateCount;
    if (m_stickyAimWorld) {
      // Re-aim every tick so the cursor follows the world point as the camera moves.
      Vec2F screen = m_app->m_worldPainter->camera().worldToScreen(*m_stickyAimWorld);
      m_lastMouseScreen = screen;
      m_app->processInput(MouseMoveEvent{Vec2F(), screen});
    }
    m_hostScript->update(dt);
    if (auto err = m_hostScript->error()) {
      if (!m_finished)
        writeResult(JsonObject{{"status", "error"}, {"error", strf("client_host.lua error: {}", *err)}}, 2);
      requestQuit();
    }
  }
}

// ---------------------------------------------------------------------------
// Input

void ClientTestMode::preUpdate() {
  if (m_inputQueue.empty())
    return;
  auto events = take(m_inputQueue);
  for (auto const& event : events)
    m_app->processInput(event);
}

Vec2F ClientTestMode::screenFromJson(Json const& event) {
  auto& camera = m_app->m_worldPainter->camera();
  if (auto world = event.opt("world"))
    return camera.worldToScreen(jsonToVec2F(*world));
  if (auto screen = event.opt("screen")) {
    // Screen coordinates use PNG convention (origin top left), engine events
    // use origin bottom left.
    Vec2F s = jsonToVec2F(*screen);
    return Vec2F(s[0], (float)camera.screenSize()[1] - s[1]);
  }
  if (auto raw = event.opt("engineScreen"))
    return jsonToVec2F(*raw);
  return m_lastMouseScreen;
}

static Key keyFromJson(String const& name) {
  if (auto key = KeyNames.maybeLeft(name))
    return *key;
  for (auto const& p : KeyNames) {
    if (p.second.equalsIgnoreCase(name))
      return p.first;
  }
  throw StarException(strf("unknown key '{}'", name));
}

static MouseButton buttonFromJson(String const& name) {
  String n = name.toLower();
  if (n == "left" || n == "primary" || n == "mouseleft") return MouseButton::Left;
  if (n == "right" || n == "alt" || n == "mouseright") return MouseButton::Right;
  if (n == "middle" || n == "mousemiddle") return MouseButton::Middle;
  if (auto b = MouseButtonNames.maybeLeft(name)) return *b;
  throw StarException(strf("unknown mouse button '{}'", name));
}

Maybe<InputEvent> ClientTestMode::parseInputEvent(Json const& event) {
  String type = event.getString("type").toLower();
  if (type == "keydown" || type == "keyup") {
    Key key = keyFromJson(event.getString("key"));
    if (type == "keyup")
      return InputEvent(KeyUpEvent{key});
    KeyMod mods = KeyMod::NoMod;
    for (auto const& m : event.getArray("mods", {}))
      mods |= KeyModNames.getLeft(m.toString());
    return InputEvent(KeyDownEvent{key, mods});
  } else if (type == "text") {
    return InputEvent(TextInputEvent{event.getString("text")});
  } else if (type == "mousemove") {
    Vec2F pos = screenFromJson(event);
    Vec2F delta = pos - m_lastMouseScreen;
    m_lastMouseScreen = pos;
    return InputEvent(MouseMoveEvent{delta, pos});
  } else if (type == "mousedown" || type == "mouseup") {
    Vec2F pos = screenFromJson(event);
    m_lastMouseScreen = pos;
    MouseButton button = buttonFromJson(event.getString("button", "left"));
    if (type == "mousedown")
      return InputEvent(MouseButtonDownEvent{button, pos});
    return InputEvent(MouseButtonUpEvent{button, pos});
  } else if (type == "wheel") {
    MouseWheel dir = event.getString("direction", "up").toLower() == "down" ? MouseWheel::Down : MouseWheel::Up;
    return InputEvent(MouseWheelEvent{dir, screenFromJson(event)});
  } else if (type == "axis") {
    return InputEvent(ControllerAxisEvent{(ControllerId)event.getUInt("controller", 0),
        ControllerAxisNames.getLeft(event.getString("axis")), event.getFloat("value")});
  } else if (type == "buttondown" || type == "buttonup") {
    auto button = ControllerButtonNames.getLeft(event.getString("button"));
    auto controller = (ControllerId)event.getUInt("controller", 0);
    if (type == "buttondown")
      return InputEvent(ControllerButtonDownEvent{controller, button});
    return InputEvent(ControllerButtonUpEvent{controller, button});
  }
  throw StarException(strf("unknown input event type '{}'", type));
}

void ClientTestMode::queueInput(Json const& event) {
  String type = event.getString("type", "").toLower();
  if (type == "aim") {
    // Sticky aim: keep the cursor on a world position every tick.
    if (event.getBool("clear", false) || !event.contains("world")) {
      m_stickyAimWorld.reset();
    } else {
      m_stickyAimWorld = jsonToVec2F(event.get("world"));
      Vec2F screen = m_app->m_worldPainter->camera().worldToScreen(*m_stickyAimWorld);
      m_lastMouseScreen = screen;
      m_inputQueue.append(MouseMoveEvent{Vec2F(), screen});
    }
    return;
  }
  if (auto e = parseInputEvent(event))
    m_inputQueue.append(*e);
}

// ---------------------------------------------------------------------------
// Screenshots

Json ClientTestMode::screenshotRequest(String const& path, Json const& opts) {
  String rel = path;
  if (!rel.endsWith(".png"))
    rel += ".png";
  if (rel.beginsWith("/") || rel.contains(".."))
    throw StarException(strf("screenshot path must be relative to outDir: '{}'", path));
  ScreenshotRequest req;
  req.id = m_nextShotId++;
  req.relPath = rel;
  req.absPath = File::relativeTo(m_outDir, rel);
  req.name = opts.getString("name", File::baseName(rel).substr(0, File::baseName(rel).size() - 4));
  req.ui = opts.getBool("ui", true);
  m_pendingShots.append(req);
  return req.id;
}

void ClientTestMode::captureScreenshots(bool uiLayer) {
  if (m_pendingShots.empty())
    return;
  Maybe<Image> image;
  List<ScreenshotRequest> remaining;
  for (auto& req : m_pendingShots) {
    if (req.ui != uiLayer) {
      remaining.append(req);
      continue;
    }
    JsonObject res{{"id", req.id}, {"name", req.name}, {"path", req.relPath}, {"ui", req.ui}};
    try {
      if (!image)
        image = m_app->renderer()->readScreenPixels();
      if (image->empty())
        throw StarException("renderer returned an empty frame");
      File::makeDirectoryRecursive(File::dirName(req.absPath));
      image->writePng(File::open(req.absPath, IOMode::Write | IOMode::Truncate));

      // Cheap stats so scenarios can assert the frame is not blank.
      uint64_t sum[3] = {0, 0, 0};
      uint64_t dark = 0;
      Set<uint32_t> colors;
      size_t n = image->width() * image->height();
      uint8_t const* d = image->data();
      for (size_t i = 0; i < n; ++i) {
        uint8_t r = d[i * 4], g = d[i * 4 + 1], b = d[i * 4 + 2];
        sum[0] += r; sum[1] += g; sum[2] += b;
        if (r < 8 && g < 8 && b < 8)
          ++dark;
        if (i % 7 == 0 && colors.size() < 100000)
          colors.add((r << 16) | (g << 8) | b);
      }
      res["ok"] = true;
      res["width"] = image->width();
      res["height"] = image->height();
      res["mean"] = JsonArray{sum[0] / (double)n, sum[1] / (double)n, sum[2] / (double)n};
      res["darkFraction"] = dark / (double)n;
      res["colors"] = colors.size();
      res["tick"] = m_phaseTicks;
    } catch (std::exception const& e) {
      res["ok"] = false;
      res["error"] = strf("{}", outputException(e, false));
    }
    m_shotResults[toString(req.id)] = res;
  }
  m_pendingShots = std::move(remaining);
}

void ClientTestMode::renderWorldDone() {
  captureScreenshots(false);
}

void ClientTestMode::renderFrameDone() {
  captureScreenshots(true);
  int64_t now = Time::monotonicMicroseconds();
  if (m_phase == Phase::Running) {
    if (m_lastFrameMicros != 0)
      m_frameIntervals.append((now - m_lastFrameMicros) / 1000.0);
    ++m_frameCount;
  }
  m_lastFrameMicros = now;
}

void ClientTestMode::markUpdateCost(int64_t micros) {
  if (m_phase == Phase::Running)
    m_updateCosts.append(micros / 1000.0);
}

void ClientTestMode::markRenderCost(int64_t micros) {
  if (m_phase == Phase::Running)
    m_renderCosts.append(micros / 1000.0);
}

static Json seriesStats(List<double> values) {
  if (values.empty())
    return JsonObject{{"count", 0}};
  sort(values);
  double sum = 0;
  for (double v : values)
    sum += v;
  auto pct = [&](double p) { return values[min<size_t>(values.size() - 1, (size_t)(p * (values.size() - 1) + 0.5))]; };
  return JsonObject{{"count", values.size()}, {"mean", sum / values.size()}, {"p50", pct(0.5)},
    {"p95", pct(0.95)}, {"p99", pct(0.99)}, {"max", values.last()}, {"min", values.first()}};
}

Json ClientTestMode::perfStats() const {
  double seconds = (Time::monotonicMicroseconds() - m_perfStartMicros) / 1000000.0;
  auto& app = m_app->appController();
  return JsonObject{
    {"seconds", seconds},
    {"frames", m_frameCount},
    {"updates", m_updateCount},
    {"avgRenderFps", seconds > 0 ? m_frameCount / seconds : 0.0},
    {"avgUpdateRate", seconds > 0 ? m_updateCount / seconds : 0.0},
    {"renderFps", app ? app->renderFps() : 0.0f},
    {"updateRate", app ? app->updateRate() : 0.0f},
    {"frameMs", seriesStats(m_frameIntervals)},
    {"updateCpuMs", seriesStats(m_updateCosts)},
    {"renderCpuMs", seriesStats(m_renderCosts)}
  };
}

// ---------------------------------------------------------------------------
// State helpers

Json ClientTestMode::playerState() const {
  auto player = m_app->m_player;
  if (!player)
    return Json();
  return JsonObject{
    {"id", player->entityId()},
    {"position", jsonFromVec2F(player->position())},
    {"velocity", jsonFromVec2F(player->velocity())},
    {"health", player->health()},
    {"maxHealth", player->maxHealth()},
    {"energy", player->energy()},
    {"maxEnergy", player->maxEnergy()},
    {"dead", player->isDead()},
    {"teleporting", player->isTeleporting()},
    {"onGround", player->movementController()->onGround()},
    {"aim", jsonFromVec2F(player->aimPosition())},
    {"world", printWorldId(m_app->m_universeClient->playerWorld())}
  };
}

Json ClientTestMode::cameraState() const {
  auto& camera = m_app->m_worldPainter->camera();
  auto rect = camera.worldScreenRect();
  return JsonObject{
    {"position", jsonFromVec2F(camera.centerWorldPosition())},
    {"zoom", camera.pixelRatio()},
    {"screenSize", jsonFromVec2U(camera.screenSize())},
    {"worldRect", JsonArray{rect.xMin(), rect.yMin(), rect.xMax(), rect.yMax()}},
    {"locked", m_cameraOverride.isValid()}
  };
}

bool ClientTestMode::overrideCamera() {
  if (!m_cameraOverride)
    return false;
  auto wc = m_app->m_universeClient->worldClient();
  if (!wc)
    return false;
  m_app->m_worldPainter->setCameraPosition(wc->geometry(), *m_cameraOverride);
  wc->setClientWindow(m_app->m_worldPainter->camera().worldTileRect());
  return true;
}

bool ClientTestMode::paneOp(String const& name, String const& op) {
  auto pane = MainInterfacePanesNames.maybeLeft(name);
  if (!pane) {
    for (auto const& p : MainInterfacePanesNames)
      if (p.second.equalsIgnoreCase(name))
        pane = p.first;
  }
  if (!pane)
    throw StarException(strf("unknown interface pane '{}'", name));
  auto pm = m_app->m_mainInterface->paneManager();
  bool open = pm->registeredPaneIsDisplayed(*pane);
  if (op == "open" && !open)
    pm->displayRegisteredPane(*pane);
  else if (op == "close" && open)
    pm->dismissRegisteredPane(*pane);
  else if (op == "toggle") {
    if (open)
      pm->dismissRegisteredPane(*pane);
    else
      pm->displayRegisteredPane(*pane);
  }
  return pm->registeredPaneIsDisplayed(*pane);
}

Json ClientTestMode::equip(Json const& item, Maybe<int> barIndex) {
  auto& root = Root::singleton();
  auto player = m_app->m_player;
  auto inventory = player->inventory();
  auto itemPtr = root.itemDatabase()->item(ItemDescriptor(item));
  if (!itemPtr)
    throw StarException(strf("cannot create item {}", item.repr()));
  CustomBarIndex index = (CustomBarIndex)barIndex.value(0);
  // Put the item into the first empty slot of a bag that accepts it.
  Maybe<InventorySlot> slot;
  List<pair<int, String>> bags;
  for (auto const& bag : root.assets()->json("/player.config:inventory.itemBags").iterateObject())
    bags.append({bag.second.getInt("priority", 0), bag.first});
  sort(bags);
  for (auto const& bag : bags) {
    if (!PlayerInventory::itemAllowedInBag(itemPtr, bag.second))
      continue;
    auto contents = inventory->bagContents(bag.second);
    if (!contents)
      continue;
    for (size_t i = 0; i < contents->size() && !slot; ++i) {
      if (!contents->at(i))
        slot = InventorySlot(BagSlot(bag.second, i));
    }
    if (slot)
      break;
  }
  if (!slot)
    throw StarException("no free inventory slot for item");
  inventory->setItem(*slot, itemPtr);
  if (!inventory->itemsAt(*slot))
    throw StarException(strf("inventory refused item in slot {}", jsonFromInventorySlot(*slot).repr()));
  // Drop any existing link to that slot so the item ends up exactly at the
  // requested bar index.
  for (CustomBarIndex i = 0; i < inventory->customBarIndexes(); ++i) {
    if (inventory->customBarPrimarySlot(i) == slot)
      inventory->setCustomBarPrimarySlot(i, {});
    if (inventory->customBarSecondarySlot(i) == slot)
      inventory->setCustomBarSecondarySlot(i, {});
  }
  // Secondary first: clearing it after would also clear a two-handed primary.
  inventory->setCustomBarSecondarySlot(index, {});
  inventory->setCustomBarPrimarySlot(index, *slot);
  inventory->selectActionBarLocation(SelectedActionBarLocation(index));
  return JsonObject{{"slot", jsonFromInventorySlot(*slot)}, {"barIndex", (int)index}, {"name", itemPtr->name()}};
}

// t.world forwarding: run sbtestWorld[name](args...) inside the player's
// current WorldServer, synchronously, under that world's lock. Only possible
// in singleplayer, where the server lives in this process.
Json ClientTestMode::worldCall(String const& name, Json const& args) {
  auto& server = m_app->m_universeServer;
  if (!server)
    return JsonObject{{"ok", false}, {"error", "t.world is only available in singleplayer (no in-process server)"}};
  auto connectionId = m_app->m_universeClient->clientContext()->connectionId();
  Json result;
  String bridgeScript = m_config.getString("worldBridgeScript", "/sbtest/lua/client_world_bridge.lua");
  bool ran = server->executeForClient(connectionId, [&](WorldServer* world, PlayerPtr) {
    shared_ptr<WorldBridgeScript> bridge;
    String worldId = world->worldId();
    for (auto& p : m_worldBridges) {
      if (p.first == world && p.second->initialized() && p.second->invoke<String>("sbtestBridgeWorldId") == worldId)
        bridge = p.second;
    }
    if (!bridge) {
      bridge = make_shared<WorldBridgeScript>();
      bridge->setScripts({bridgeScript});
      // Same world-level host callbacks as the sim tool, so sbtest_world.lua's
      // [host] helpers (setTile, fillRect, setTimeOfDay, stat, ...) work here too.
      bridge->addCallbacks("testing", makeSbtestWorldCallbacks([world]() -> WorldServer* { return world; }));
      bridge->init(world);
      if (!bridge->initialized()) {
        result = JsonObject{{"ok", false}, {"error", strf("world bridge failed to load: {}", bridge->error().value("?"))}};
        return;
      }
      bridge->invoke("sbtestBridgeSetWorldId", worldId);
      m_worldBridges.append({world, bridge});
    }
    result = bridge->invoke<Json>("sbtestBridgeCall", name, args).value(
        JsonObject{{"ok", false}, {"error", strf("world bridge call failed: {}", bridge->error().value("?"))}});
  });
  if (!ran)
    return JsonObject{{"ok", false}, {"error", "player is not in a server world right now"}};
  return result;
}

// ---------------------------------------------------------------------------
// The `testing` callback table (DESIGN.md section 4 + client extras)

LuaCallbacks ClientTestMode::makeTestingCallbacks() {
  LuaCallbacks callbacks;

  callbacks.registerCallback("config", [this]() -> Json {
    JsonObject c = m_config.toObject();
    c["host"] = "client";
    c["outDir"] = m_outDir;
    if (!c.contains("params") || !c["params"].isType(Json::Type::Object))
      c["params"] = JsonObject();
    if (!c.contains("timeout"))
      c["timeout"] = 3600;
    c["world"] = m_worldSpec;
    return c;
  });

  callbacks.registerCallback("report", [this](Json const& event) {
    appendEvent(event);
  });

  callbacks.registerCallback("finish", [this](Json const& result) {
    String status = result.getString("status", "error");
    int code = exitCodeForStatus(status);
    // Errors before the scenario ran (e.g. the scenario file failed to load)
    // are setup errors.
    if (status == "error" && m_phase < Phase::Running)
      code = 3;
    writeResult(result, code);
    requestQuit();
  });

  callbacks.registerCallback("wallClock", [this]() -> double { return wallClock(); });

  callbacks.registerCallback("phase", [this]() -> String { return phaseName(m_phase); });

  callbacks.registerCallback("screenshot", [this](String const& path, Maybe<Json> const& opts) -> Json {
    return screenshotRequest(path, opts.value(JsonObject()));
  });

  callbacks.registerCallback("screenshotResult", [this](int id) -> Json {
    return m_shotResults.value(toString(id));
  });

  callbacks.registerCallback("input", [this](Json const& event) {
    if (event.isType(Json::Type::Array)) {
      for (auto const& e : event.iterateArray())
        queueInput(e);
    } else {
      queueInput(event);
    }
  });

  callbacks.registerCallback("releaseAll", [this]() {
    // Release every held key and mouse button.
    for (auto const& held : m_app->m_heldKeyEvents)
      m_inputQueue.append(KeyUpEvent{held.key});
    for (auto button : {MouseButton::Left, MouseButton::Right, MouseButton::Middle})
      m_inputQueue.append(MouseButtonUpEvent{button, m_lastMouseScreen});
    m_inputQueue.append(ControllerAxisEvent{0, ControllerAxis::LeftX, 0.0f});
    m_inputQueue.append(ControllerAxisEvent{0, ControllerAxis::LeftY, 0.0f});
  });

  callbacks.registerCallback("bindKeys", [this](String const& action) -> Json {
    return m_app->m_root->configuration()->get("bindings").get(action, JsonArray());
  });

  callbacks.registerCallback("perf", [this]() -> Json { return perfStats(); });

  callbacks.registerCallback("perfReset", [this]() {
    m_perfStartMicros = Time::monotonicMicroseconds();
    m_frameIntervals.clear();
    m_updateCosts.clear();
    m_renderCosts.clear();
    m_frameCount = 0;
    m_updateCount = 0;
  });

  callbacks.registerCallback("playerState", [this]() -> Json { return playerState(); });

  callbacks.registerCallback("camera", [this]() -> Json { return cameraState(); });

  callbacks.registerCallback("setCamera", [this](Maybe<Vec2F> const& pos) {
    m_cameraOverride = pos;
  });

  callbacks.registerCallback("setZoom", [this](float zoom) {
    m_app->m_root->configuration()->set("zoomLevel", zoom);
    m_app->m_worldPainter->camera().setPixelRatio(zoom);
  });

  callbacks.registerCallback("worldToScreen", [this](Vec2F const& world) -> Vec2F {
    auto& camera = m_app->m_worldPainter->camera();
    Vec2F s = camera.worldToScreen(world);
    return Vec2F(s[0], (float)camera.screenSize()[1] - s[1]);
  });

  callbacks.registerCallback("screenToWorld", [this](Vec2F const& screen) -> Vec2F {
    auto& camera = m_app->m_worldPainter->camera();
    return camera.screenToWorld(Vec2F(screen[0], (float)camera.screenSize()[1] - screen[1]));
  });

  callbacks.registerCallback("pane", [this](String const& name, Maybe<String> const& op) -> bool {
    return paneOp(name, op.value("query"));
  });

  callbacks.registerCallback("closeWindows", [this]() {
    // Dismiss regular and modal windows (mod welcome popups etc.), not the HUD.
    m_app->m_mainInterface->paneManager()->dismissAllPanes({PaneLayer::Window, PaneLayer::ModalWindow});
  });

  callbacks.registerCallback("setHudVisible", [this](bool visible) {
    m_app->m_mainInterface->setHudVisible(visible);
  });

  callbacks.registerCallback("equip", [this](Json const& item, Maybe<int> const& barIndex) -> Json {
    return equip(item, barIndex);
  });

  callbacks.registerCallback("worldCall", [this](String const& name, Maybe<Json> const& args) -> Json {
    return worldCall(name, args.value(JsonArray()));
  });

  callbacks.registerCallback("worldInfo", [this]() -> Json {
    auto wc = m_app->m_universeClient->worldClient();
    if (!wc || !wc->inWorld())
      return Json();
    auto geometry = wc->geometry();
    return JsonObject{
      {"id", printWorldId(m_app->m_universeClient->playerWorld())},
      {"size", jsonFromVec2U(geometry.size())},
      {"timeOfDay", wc->timeOfDay()},
      {"dayLength", wc->dayLength()},
      {"gravity", wc->gravity(m_app->m_player->position())},
      {"singleplayer", (bool)m_app->m_universeServer},
      {"spec", m_worldSpec}
    };
  });

  callbacks.registerCallback("movePlayer", [this](Vec2F const& pos) {
    m_app->m_player->moveTo(pos);
  });

  callbacks.registerCallback("quit", [this](Maybe<int> const& code) {
    // Emergency exit without a scenario result (normal flow uses finish()).
    writeResult(JsonObject{{"status", "error"}, {"error", "testing.quit() called"}}, code.value(2));
    requestQuit();
  });

  return callbacks;
}

void ClientTestMode::shutdownDone() {
  if (!m_finished)
    writeResult(JsonObject{{"status", "error"}, {"error", strf("client shut down before the scenario finished (phase {})", phaseName(m_phase))}}, 2);
  Logger::info("[sbtest] exiting with code {}", (int)m_exitCode);
  _exit(m_exitCode);
}

}
