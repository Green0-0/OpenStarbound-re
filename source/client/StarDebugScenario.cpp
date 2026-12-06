#include "StarDebugScenario.hpp"
#include "StarDebugWorldgenBindings.hpp"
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
#include "StarStatistics.hpp"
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
#include "StarActorMovementController.hpp"
#include "StarMainInterface.hpp"
#include "StarWorldPainter.hpp"
#include "StarChat.hpp"

#include <mutex>

namespace Star {

// ---------------------------------------------------------------------------
// Native binding registry

static Mutex& bindingMutex() {
  static Mutex mutex;
  return mutex;
}

static StringMap<DebugBindingFactory>& bindingRegistry() {
  static StringMap<DebugBindingFactory> registry;
  return registry;
}

// Built-in native bindings. Add the binding of a new engine feature here.
static void registerBuiltinDebugScenarioBindings() {
  registerDebugScenarioBinding("worldgen", &makeDebugWorldgenCallbacks);
}

static void ensureBuiltinBindings() {
  static std::once_flag once;
  std::call_once(once, registerBuiltinDebugScenarioBindings);
}

void registerDebugScenarioBinding(String const& name, DebugBindingFactory factory) {
  MutexLocker locker(bindingMutex());
  bindingRegistry()[name] = std::move(factory);
}

StringList debugScenarioBindingNames() {
  ensureBuiltinBindings();
  MutexLocker locker(bindingMutex());
  return bindingRegistry().keys();
}

static Maybe<DebugBindingFactory> debugScenarioBinding(String const& name) {
  ensureBuiltinBindings();
  MutexLocker locker(bindingMutex());
  return bindingRegistry().maybe(name);
}

// Group names that must not be replaced by a native binding.
static StringSet const ReservedLuaGroups = {
  "scenario", "player", "status", "world", "root", "sb", "universe", "interface", "chat", "camera",
  "input", "celestial", "team", "voice", "renderer", "clipboard", "widget", "config", "pane"
};

static char const* SpectatorEffectCategory = "debugscenarioSpectator";
static char const* ScenarioEffectCategory = "debugscenario";

// ---------------------------------------------------------------------------

DebugScenario::DebugScenario(ClientApplication* app, Json definition, PlayerPtr selectedPlayer)
  : m_app(app), m_definition(std::move(definition)), m_selectedPlayer(std::move(selectedPlayer)) {}

DebugScenario::~DebugScenario() {
  // Normally stop() + uninstall() already ran; this is only a safety net.
  if (m_installed)
    uninstall();
}

Json const& DebugScenario::definition() const {
  return m_definition;
}

String DebugScenario::id() const {
  return m_definition.getString("id", "");
}

PlayerPtr DebugScenario::selectedPlayer() const {
  return m_selectedPlayer;
}

PlayerPtr DebugScenario::player() const {
  return m_player;
}

bool DebugScenario::spectator() const {
  return m_spectator;
}

String DebugScenario::storagePath(String const& sub) const {
  String base = strf("debug/{}", id());
  return Root::singleton().toStoragePath(sub.empty() ? base : strf("{}/{}", base, sub));
}

String DebugScenario::universeStorageDirectory() const {
  return storagePath("universe");
}

void DebugScenario::install() {
  auto& root = Root::singleton();

  // Re-validate (also guards the id, which becomes a directory name).
  m_definition = normalizeDebugScenario(m_definition, m_definition.getString("path", "/debugscenarios/unknown.debugscenario"));

  for (auto const& binding : m_definition.getArray("bindings")) {
    String name = binding.toString();
    if (ReservedLuaGroups.contains(name))
      throw DebugScenarioException::format("binding name '{}' is reserved", name);
    if (!debugScenarioBinding(name))
      throw DebugScenarioException::format("unknown native binding '{}' (registered: {})", name, debugScenarioBindingNames().join(", "));
  }

  // Fresh throwaway storage; the universe survives only if asked to.
  auto wipe = [](String const& dir) {
    if (File::isDirectory(dir))
      File::removeDirectoryRecursive(dir);
  };
  File::makeDirectoryRecursive(storagePath(""));
  wipe(storagePath("player"));
  wipe(storagePath("universeclient"));
  if (!m_definition.get("universe").getBool("persistent", false))
    wipe(storagePath("universe"));
  File::makeDirectoryRecursive(storagePath("player"));
  File::makeDirectoryRecursive(storagePath("universe"));

  m_player = buildPlayer();

  if (m_selectedPlayer) {
    // "select" mode: bring the character's ship along (copy, never written back).
    String shipFile = strf("{}.shipworld", m_player->uuid().hex());
    String realShip = File::relativeTo(root.toStoragePath("player"), shipFile);
    if (File::isFile(realShip))
      File::copy(realShip, File::relativeTo(storagePath("player"), shipFile));
  }

  m_playerStorage = make_shared<PlayerStorage>(storagePath("player"));
  m_playerStorage->savePlayer(m_player);
  m_statistics = make_shared<Statistics>(storagePath("player")); // no statistics service: no achievements
  m_universeClient = m_app->createUniverseClient(m_playerStorage, m_statistics, storagePath("universeclient"));

  m_savedZoomLevel = root.configuration()->get("zoomLevel");
  m_hudVisible = m_definition.getBool("hud", true);

  // Swap last: nothing above may leave the app half switched.
  m_savedPlayerStorage = m_app->m_playerStorage;
  m_savedStatistics = m_app->m_statistics;
  m_savedUniverseClient = m_app->m_universeClient;
  m_app->m_playerStorage = m_playerStorage;
  m_app->m_statistics = m_statistics;
  m_app->m_universeClient = m_universeClient;
  m_installed = true;

  Logger::info("DebugScenario: launching '{}' ({}), storage {}", id(), m_definition.getString("path", ""), storagePath(""));
}

PlayerPtr DebugScenario::buildPlayer() {
  auto& root = Root::singleton();
  Json pc = m_definition.get("player");
  PlayerPtr player;

  if (pc.getString("mode") == "select") {
    if (!m_selectedPlayer)
      throw DebugScenarioException("this scenario uses a selected character, but none was selected");
    // A copy: whatever happens in the scenario never reaches the real save.
    player = root.playerFactory()->diskLoadPlayer(m_selectedPlayer->diskStore());
  } else {
    // Temporary player, built like ClientTestMode's fixture player.
    String species = pc.getString("species", "human");
    if (!root.speciesDatabase()->allSpecies().contains(species))
      throw DebugScenarioException::format("player.species '{}' does not exist", species);
    auto speciesDef = root.speciesDatabase()->species(species);
    auto options = speciesDef->options();

    size_t genderChoice = 0;
    if (auto gender = pc.optString("gender")) {
      for (size_t i = 0; i < options.genderOptions.size(); ++i) {
        if (options.genderOptions[i].name.equalsIgnoreCase(*gender) || GenderNames.getRight(options.genderOptions[i].gender).equalsIgnoreCase(*gender))
          genderChoice = i;
      }
    }

    auto choice = [&](char const* key) { return (size_t)pc.getUInt(key, 0); };
    auto results = root.speciesDatabase()->createHumanoid(pc.getString("name", "Tester"), species, genderChoice,
        choice("bodyColor"), choice("alty"), choice("hair"), choice("heady"), choice("shirt"),
        choice("shirtColor"), choice("pants"), choice("pantsColor"), choice("personality"));

    player = root.playerFactory()->create();
    String difficulty = pc.getString("difficulty", "casual");
    if (!PlayerModeNames.hasRightValue(difficulty))
      throw DebugScenarioException::format("player.difficulty '{}' is not one of casual, survival, hardcore", difficulty);
    player->setModeType(PlayerModeNames.getLeft(difficulty));
    player->setHumanoidParameters(results.humanoidParameters);
    player->setIdentity(results.identity);
    // Not set for factory-created players; AiInterface needs it.
    player->setShipSpecies(species);
    player->refreshHumanoidParameters();
    for (auto p : EquipmentSlotNames) {
      if (auto equipment = results.armor.maybe(p.second))
        player->inventory()->setItem(InventorySlot(p.first), root.itemDatabase()->item(ItemDescriptor(equipment.value())));
      else
        player->inventory()->consumeSlot(InventorySlot(p.first));
    }
    player->refreshEquipment();
    player->finalizeCreation();

    // A fresh character has the broken T0 ship; default to the repaired one.
    // (Applied locally: the client context does not exist yet.)
    ShipUpgrades upgrades = player->shipUpgrades();
    upgrades.apply(pc.get("shipUpgrades", JsonObject{{"shipLevel", 1}}));
    player->setShipUpgrades(upgrades);
  }

  // No intro mission instance, no intro cinematic.
  player->log()->setIntroComplete(true);
  return player;
}

void DebugScenario::clientStarted() {
  if (!m_installed)
    return;
  try {
    m_universeClient->setLuaCallbacks("scenario", makeScenarioCallbacks());
    auto context = makeContext();
    for (auto const& binding : m_definition.getArray("bindings")) {
      String name = binding.toString();
      if (auto factory = debugScenarioBinding(name))
        m_universeClient->setLuaCallbacks(name, (*factory)(context));
    }
  } catch (std::exception const& e) {
    // Called from inside ClientApplication::changeState: defer the error.
    m_pendingAction = {Action::Error, strf("Debug scenario '{}': cannot create its Lua bindings: {}", id(), outputException(e, false))};
  }
}

DebugScenarioContext DebugScenario::makeContext() const {
  return DebugScenarioContext{m_app, m_universeClient, m_app->m_universeServer, m_app->m_worldPainter, m_app->m_mainInterface, m_definition};
}

void DebugScenario::stop() {
  if (m_hostScript) {
    if (m_hostScript->initialized())
      m_hostScript->uninit();
    m_hostScript.reset();
  }
}

void DebugScenario::uninstall() {
  if (!m_installed)
    return;
  m_installed = false;

  // LuaRoot cannot remove callback groups; replace them with empty tables so
  // whatever the factories captured is released with them.
  if (m_universeClient) {
    m_universeClient->setLuaCallbacks("scenario", LuaCallbacks());
    for (auto const& binding : m_definition.getArray("bindings"))
      m_universeClient->setLuaCallbacks(binding.toString(), LuaCallbacks());
  }

  m_app->m_playerStorage = m_savedPlayerStorage;
  m_app->m_statistics = m_savedStatistics;
  m_app->m_universeClient = m_savedUniverseClient;
  if (m_app->m_player == m_player)
    m_app->m_player.reset();
  if (m_savedZoomLevel)
    Root::singleton().configuration()->set("zoomLevel", m_savedZoomLevel);

  m_hostScript.reset();
  // The universe server has been stopped and joined by now, so dropping the
  // server-side contexts cannot race a world thread.
  m_serverContexts.clear();
  Logger::info("DebugScenario: '{}' ended", id());
}

// ---------------------------------------------------------------------------
// Setup phases

bool DebugScenario::playerReady() const {
  auto& uc = m_universeClient;
  if (!uc || !uc->isConnected())
    return false;
  auto wc = uc->worldClient();
  return wc && wc->inWorld() && m_player && m_player->inWorld() && !m_player->isTeleporting() && !uc->playerWorld().empty();
}

bool DebugScenario::atTargetWorld() const {
  if (m_targetWorldPrefix.empty())
    return true;
  return printWorldId(m_universeClient->playerWorld()).beginsWith(m_targetWorldPrefix);
}

Maybe<WarpAction> DebugScenario::resolveWarp(Json const& spec, bool initial) {
  if (spec.isType(Json::Type::String)) {
    auto action = parseWarpAction(spec.toString());
    if (auto w = action.ptr<WarpToWorld>())
      m_targetWorldPrefix = printWorldId(w->world);
    return action;
  }
  if (!spec.isType(Json::Type::Object))
    throw DebugScenarioException("a world spec must be a warp string or an object");

  String type = spec.getString("type", "ship");
  SpawnTarget spawn;
  if (auto sp = spec.opt("spawn"); sp && !sp->isNull())
    spawn = SpawnTargetPosition(jsonToVec2F(*sp));

  m_targetWorldPrefix = "";
  if (type == "ship") {
    m_targetWorldPrefix = "ClientShipWorld:";
    if (initial)
      return {}; // a fresh scenario player starts on its ship; spawn is applied on arrival
    if (spawn)
      return WarpAction(WarpToWorld(ClientShipWorldId(m_player->uuid()), spawn));
    return WarpAction(WarpAlias::OwnShip);
  } else if (type == "instance") {
    String name = spec.getString("name", "");
    if (name.empty())
      throw DebugScenarioException("world type 'instance' needs 'name'");
    // Only the definition's world is checked: scenarios may create instance
    // worlds at runtime.
    if (initial && !Root::singleton().assets()->json("/instance_worlds.config").contains(name))
      throw DebugScenarioException::format("instance world '{}' is not defined in /instance_worlds.config", name);
    Maybe<Uuid> uuid;
    if (auto u = spec.optString("uuid"))
      uuid = Uuid(*u);
    Maybe<float> level = spec.optFloat("level");
    m_targetWorldPrefix = strf("InstanceWorld:{}:", name);
    return WarpAction(WarpToWorld(InstanceWorldId(name, uuid, level), spawn));
  } else if (type == "celestial") {
    String coord = spec.getString("coordinate", "");
    if (coord.beginsWith("CelestialWorld:"))
      coord = coord.substr(15);
    CelestialCoordinate c{Json(coord)};
    m_targetWorldPrefix = printWorldId(CelestialWorldId(c));
    return WarpAction(WarpToWorld(CelestialWorldId(c), spawn));
  } else if (type == "warp") {
    auto action = parseWarpAction(spec.getString("warp", ""));
    if (auto w = action.ptr<WarpToWorld>()) {
      if (auto instance = w->world.ptr<InstanceWorldId>())
        m_targetWorldPrefix = strf("InstanceWorld:{}:", instance->instance);
      else
        m_targetWorldPrefix = printWorldId(w->world);
    }
    return action;
  }
  throw DebugScenarioException::format("unknown world type '{}' (ship, instance, celestial, warp)", type);
}

void DebugScenario::playerArrived() {
  Json pc = m_definition.get("player");
  if (auto& server = m_app->m_universeServer) {
    // The server decides the admin flag and syncs it to the client player.
    server->setAdmin(m_universeClient->clientContext()->connectionId(), pc.getBool("admin", false));
  }
  if (pc.getBool("invulnerable", false)) {
    m_player->statusController()->setPersistentEffects(ScenarioEffectCategory,
        {PersistentStatusEffect(StatModifier(StatValueModifier{"invulnerable", 1.0f}))});
  }
  for (auto const& item : pc.getArray("items", {})) {
    try {
      m_player->giveItem(ItemDescriptor(item));
    } catch (std::exception const& e) {
      reportError(strf("cannot give item {}: {}", item.repr(), outputException(e, false)));
    }
  }
}

void DebugScenario::startHostScripts() {
  StringList scripts = jsonToStringList(m_definition.getArray("scripts"));
  if (scripts.empty())
    return;
  m_hostScript = make_shared<HostScript>();
  m_hostScript->setLuaRoot(m_universeClient->luaRoot());
  m_hostScript->setScripts(scripts);
  m_hostScript->addCallbacks("player", LuaBindings::makePlayerCallbacks(m_player.get()));
  m_hostScript->addCallbacks("status", LuaBindings::makeStatusControllerCallbacks(m_player->statusController()));
  m_hostScript->setUpdateDelta(1);
  m_hostErrorReported = false;
  if (!m_hostScript->init()) {
    m_hostErrorReported = true;
    reportError(strf("host script failed to initialize: {}", m_hostScript->error().value("unknown error")));
  }
}

DebugScenario::Action DebugScenario::update(float dt) {
  if (!m_installed)
    return {};
  if (m_pendingAction.type != Action::None)
    return take(m_pendingAction);

  m_phaseTime += dt;
  auto setPhase = [this](Phase phase) {
    m_phase = phase;
    m_phaseTime = 0;
  };

  try {
    applyHudVisibility();

    if (m_phase == Phase::Connecting) {
      if (!playerReady()) {
        if (m_phaseTime > 90.0)
          return {Action::Error, strf("Debug scenario '{}': the player never entered a world", id())};
        return {};
      }
      playerArrived();
      m_targetWarp.reset();
      m_targetWorldPrefix = "";
      if (auto world = m_definition.opt("world"))
        m_targetWarp = resolveWarp(*world, true);
      m_warpSent = false;
      setPhase(m_targetWarp ? Phase::Warping : Phase::Settling);
      m_settleTicks = 0;

    } else if (m_phase == Phase::Warping) {
      if (!m_warpSent) {
        // With an explicit spawn the player is placed on arrival, so the quick
        // warp is safe; otherwise the beam-in hides the region streaming in.
        bool explicitSpawn = false;
        if (auto w = m_targetWarp->ptr<WarpToWorld>())
          explicitSpawn = w->target.is<SpawnTargetPosition>();
        m_universeClient->warpPlayer(*m_targetWarp, !explicitSpawn, "default", false);
        m_warpSent = true;
      } else if (m_phaseTime > 0.25 && playerReady() && atTargetWorld()) {
        setPhase(Phase::Settling);
        m_settleTicks = 0;
      } else if (m_phaseTime > 60.0) {
        return {Action::Error, strf("Debug scenario '{}': could not reach world '{}' (player is at '{}').\nCheck the scenario's \"world\" entry and starbound.log.",
            id(), m_targetWorldPrefix, printWorldId(m_universeClient->playerWorld()))};
      }

    } else if (m_phase == Phase::Settling) {
      if (playerReady()) {
        if (m_settleTicks++ == 0) {
          if (auto world = m_definition.opt("world")) {
            if (auto sp = world->opt("spawn"); sp && !sp->isNull())
              m_player->moveTo(jsonToVec2F(*sp));
          }
        }
        if (m_settleTicks >= 30) {
          setPhase(Phase::Running);
          startHostScripts();
        }
      }

    } else if (m_phase == Phase::Running) {
      if (m_hostScript) {
        m_hostScript->update(m_hostScript->updateDt(dt));
        if (auto error = m_hostScript->error()) {
          if (!m_hostErrorReported) {
            m_hostErrorReported = true;
            reportError(strf("host script error (scripts stopped; Esc > quit, or scenario.restart()): {}", *error));
          }
        } else {
          m_hostErrorReported = false; // re-initialized after an asset reload
        }
      }
    }
  } catch (std::exception const& e) {
    if (m_phase == Phase::Running) {
      // Something in the running scenario: keep the session, show the error.
      reportError(strf("{}", outputException(e, false)));
    } else {
      return {Action::Error, strf("Debug scenario '{}' failed to start:\n{}", id(), outputException(e, false))};
    }
  }

  return take(m_pendingAction);
}

void DebugScenario::reportError(String const& message) {
  Logger::error("DebugScenario '{}': {}", id(), message);
  auto mainInterface = m_app->m_mainInterface;
  if (!mainInterface)
    return;
  mainInterface->queueMessage(strf("^red;Scenario error^reset; (see chat / log)"));
  if (auto chat = mainInterface->paneManager()->registeredPane<Chat>(MainInterfacePanes::Chat)) {
    ConnectionId connection = m_universeClient && m_universeClient->clientContext() ? m_universeClient->clientContext()->connectionId() : ServerConnectionId;
    ChatReceivedMessage chatMessage({MessageContext::Mode::CommandResult, ""}, connection, "", strf("^red;[scenario {}]^reset; {}", id(), message));
    chat->addMessages({chatMessage}, true);
  }
}

// ---------------------------------------------------------------------------
// Camera, spectator, HUD

Vec2F DebugScenario::clampToWorld(Vec2F pos) const {
  auto wc = m_universeClient ? m_universeClient->worldClient() : WorldClientPtr();
  if (!wc || !wc->inWorld())
    return pos;
  auto geometry = wc->geometry();
  pos = geometry.xwrap(pos); // worlds wrap horizontally
  pos[1] = clamp(pos[1], 0.0f, (float)geometry.height());
  return pos;
}

bool DebugScenario::overrideCamera() {
  if (!m_installed || !m_cameraOverride)
    return false;
  auto wc = m_universeClient->worldClient();
  if (!wc || !wc->inWorld())
    return false;
  m_cameraOverride = clampToWorld(*m_cameraOverride);
  m_app->m_worldPainter->setCameraPosition(wc->geometry(), *m_cameraOverride);
  // Sectors load around the camera, not the player.
  wc->setClientWindow(m_app->m_worldPainter->camera().worldTileRect());
  return true;
}

void DebugScenario::setSpectator(bool spectator) {
  if (spectator == m_spectator)
    return;
  m_spectator = spectator;
  auto status = m_player->statusController();
  if (spectator) {
    // "invisible" hides the player's drawables (Player::render), "invulnerable"
    // makes Player::queryHit ignore every damage source.
    status->setPersistentEffects(SpectatorEffectCategory, {
        PersistentStatusEffect(StatModifier(StatValueModifier{"invisible", 1.0f})),
        PersistentStatusEffect(StatModifier(StatValueModifier{"invulnerable", 1.0f})),
        PersistentStatusEffect(StatModifier(StatValueModifier{"statusImmunity", 1.0f}))
      });
    if (!m_cameraOverride) {
      auto wc = m_universeClient->worldClient();
      m_cameraOverride = wc && wc->inWorld() ? m_app->m_worldPainter->camera().centerWorldPosition() : m_player->position();
      m_spectatorOwnsCamera = true;
    }
    m_player->endPrimaryFire();
    m_player->endAltFire();
    m_player->endTrigger();
    m_lastWorld = printWorldId(m_universeClient->playerWorld());
  } else {
    status->clearPersistentEffects(SpectatorEffectCategory);
    if (m_spectatorOwnsCamera) {
      m_cameraOverride.reset();
      m_spectatorOwnsCamera = false;
    }
  }
}

void DebugScenario::preUpdate(float) {
  if (m_installed && m_fullBright && m_universeClient) {
    if (auto worldClient = m_universeClient->worldClient()) {
      if (worldClient->fullBright() != *m_fullBright)
        worldClient->setFullBright(*m_fullBright);
    }
  }
  if (!m_installed || !m_spectator || !m_player)
    return;
  if (!m_player->inWorld() || m_player->isTeleporting())
    return;

  // A free camera owned by spectator mode restarts at the player after a warp.
  String world = printWorldId(m_universeClient->playerWorld());
  if (m_lastWorld && *m_lastWorld != world && m_spectatorOwnsCamera)
    m_cameraOverride = m_player->position();
  m_lastWorld = world;

  // Ghost: no collision, no gravity, parked at the camera so the server keeps
  // simulating the area being looked at. Control parameters are per tick.
  static ActorMovementParameters const ghostParameters(JsonObject{{"collisionEnabled", false}, {"gravityEnabled", false}});
  m_player->movementController()->controlParameters(ghostParameters);
  if (m_cameraOverride)
    m_player->moveTo(clampToWorld(*m_cameraOverride));
  else
    m_player->movementController()->setVelocity(Vec2F());

  // No world interaction: empty hands, nothing fired or used.
  if (!m_player->inventory()->selectedActionBarLocation().empty())
    m_player->inventory()->selectActionBarLocation({});
  m_player->endPrimaryFire();
  m_player->endAltFire();
  m_player->endTrigger();
}

void DebugScenario::setHudVisible(bool visible) {
  m_hudVisible = visible;
  applyHudVisibility();
}

// Hides the HUD panes only (action bar, status, team bar), not
// windows: scenario panes stay usable. interface.setHudVisible(false) is the
// full F1-style hide.
void DebugScenario::applyHudVisibility() {
  auto mainInterface = m_app->m_mainInterface;
  if (!mainInterface)
    return;
  auto paneManager = mainInterface->paneManager();
  bool visible = m_hudVisible && !m_spectator;
  if (!visible) {
    for (auto pane : {MainInterfacePanes::ActionBar, MainInterfacePanes::TeamBar, MainInterfacePanes::StatusPane}) {
      if (paneManager->registeredPaneIsDisplayed(pane))
        paneManager->dismissRegisteredPane(pane);
    }
    m_hudHidden = true;
  } else if (m_hudHidden) {
    for (auto pane : {MainInterfacePanes::ActionBar, MainInterfacePanes::TeamBar, MainInterfacePanes::StatusPane})
      paneManager->displayRegisteredPane(pane);
    m_hudHidden = false;
  }
}

// ---------------------------------------------------------------------------
// Server-side calls (singleplayer only)

Json DebugScenario::serverCall(String const& function, LuaVariadic<Json> const& args) {
  auto server = m_app->m_universeServer;
  if (!server)
    throw DebugScenarioException("scenario.serverCall: no local universe server");
  StringList scripts = jsonToStringList(m_definition.getArray("serverScripts"));
  if (scripts.empty())
    throw DebugScenarioException("scenario.serverCall: the scenario has no \"serverScripts\"");

  Json result;
  Maybe<String> error;
  auto connectionId = m_universeClient->clientContext()->connectionId();
  auto weak = weak_from_this();
  bool ran = server->executeForClient(connectionId, [&](WorldServer* world, PlayerPtr) {
    // Runs synchronously on this thread under the world's lock.
    String worldId = world->worldId();
    shared_ptr<ServerScript> script;
    for (auto& context : m_serverContexts) {
      if (context.world == world && context.worldId == worldId && context.script->initialized())
        script = context.script;
    }
    if (!script) {
      script = make_shared<ServerScript>();
      script->setScripts(scripts);
      LuaCallbacks scenario;
      scenario.registerCallback("id", [weak]() -> String { if (auto s = weak.lock()) return s->id(); return ""; });
      scenario.registerCallback("config", [weak]() -> Json { if (auto s = weak.lock()) return s->m_definition.get("config"); return Json(); });
      scenario.registerCallback("definition", [weak]() -> Json { if (auto s = weak.lock()) return s->m_definition; return Json(); });
      scenario.registerCallback("getData", [weak](String const& key) -> Json { if (auto s = weak.lock()) return s->m_data.value(key); return Json(); });
      scenario.registerCallback("setData", [weak](String const& key, Json const& value) { if (auto s = weak.lock()) s->m_data[key] = value; });
      script->addCallbacks("scenario", scenario);
      script->init(world);
      if (!script->initialized()) {
        error = String(strf("server scripts failed to load: {}", script->error().value("unknown error")));
        return;
      }
      // Kept (never destroyed) until the universe server has stopped.
      m_serverContexts.append({world, worldId, script});
    }
    auto& context = *script->context();
    if (context.get(function) == LuaNil) {
      error = String(strf("server scripts have no global function '{}'", function));
      return;
    }
    if (auto r = script->invoke<Json>(function, args))
      result = *r;
    else if (auto e = script->error())
      error = *e;
  });
  if (error)
    throw DebugScenarioException::format("scenario.serverCall('{}'): {}", function, *error);
  if (!ran)
    throw DebugScenarioException("scenario.serverCall: the player is not in a server world right now");
  return result;
}

// ---------------------------------------------------------------------------
// The `scenario` callback table (host scripts and every ScriptPane)

LuaCallbacks DebugScenario::makeScenarioCallbacks() {
  LuaCallbacks callbacks;
  // Panes may outlive the scenario object by a few frames during teardown.
  auto weak = weak_from_this();
  auto self = [weak]() -> DebugScenarioPtr {
    auto s = weak.lock();
    if (!s || !s->m_installed)
      throw DebugScenarioException("the debug scenario has ended");
    return s;
  };

  callbacks.registerCallback("id", [self]() -> String { return self()->id(); });
  callbacks.registerCallback("definition", [self]() -> Json { return self()->m_definition; });
  callbacks.registerCallback("config", [self]() -> Json { return self()->m_definition.get("config"); });
  callbacks.registerCallback("phase", [self]() -> String {
    switch (self()->m_phase) {
      case Phase::Connecting: return "connecting";
      case Phase::Warping: return "warping";
      case Phase::Settling: return "settling";
      case Phase::Running: return "running";
    }
    return "";
  });

  // Deferred: the app tears the scenario down after this tick's scripts ran.
  callbacks.registerCallback("exit", [self]() { self()->m_pendingAction = {Action::Exit, ""}; });
  callbacks.registerCallback("restart", [self]() { self()->m_pendingAction = {Action::Restart, ""}; });

  callbacks.registerCallback("warp", [self](Json const& spec, Maybe<bool> animate) {
    auto s = self();
    auto action = s->resolveWarp(spec, false);
    if (!action)
      throw DebugScenarioException("scenario.warp: nothing to warp to");
    s->m_universeClient->warpPlayer(*action, animate.value(true), "default", false);
  });
  callbacks.registerCallback("worldId", [self]() -> String {
    return printWorldId(self()->m_universeClient->playerWorld());
  });

  callbacks.registerCallback("setCameraOverride", [self](Maybe<Vec2F> const& position) {
    auto s = self();
    s->m_cameraOverride = position ? s->clampToWorld(*position) : Maybe<Vec2F>();
    // Moving the spectator camera keeps it the spectator's (cleared when
    // spectating ends); a camera set outside spectator mode is the script's.
    if (!s->m_spectator)
      s->m_spectatorOwnsCamera = false;
    if (!position && s->m_spectator) {
      // A spectator always needs a camera to follow: fall back to the player.
      s->m_cameraOverride = s->m_player->position();
      s->m_spectatorOwnsCamera = true;
    }
  });
  callbacks.registerCallback("cameraOverride", [self]() -> Maybe<Vec2F> { return self()->m_cameraOverride; });

  callbacks.registerCallback("setSpectator", [self](bool spectator) { self()->setSpectator(spectator); });
  callbacks.registerCallback("spectator", [self]() -> bool { return self()->m_spectator; });

  callbacks.registerCallback("setHudVisible", [self](bool visible) { self()->setHudVisible(visible); });
  callbacks.registerCallback("hudVisible", [self]() -> bool { return self()->m_hudVisible; });

  // Lighting off (everything fully lit), e.g. to inspect caves with a free camera.
  callbacks.registerCallback("setFullBright", [self](bool fullBright) { self()->m_fullBright = fullBright; });
  callbacks.registerCallback("fullBright", [self]() -> bool { return self()->m_fullBright.value(false); });

  callbacks.registerCallback("inputFocus", [self]() -> bool {
    auto s = self();
    auto mainInterface = s->m_app->m_mainInterface;
    return mainInterface && (mainInterface->inputFocus() || mainInterface->escapeDialogOpen());
  });

  callbacks.registerCallback("serverCall", [self](String const& function, LuaVariadic<Json> const& args) -> Json {
    return self()->serverCall(function, args);
  });

  callbacks.registerCallback("setData", [self](String const& key, Json const& value) {
    auto s = self();
    if (value.isNull())
      s->m_data.remove(key);
    else
      s->m_data[key] = value;
  });
  callbacks.registerCallback("getData", [self](String const& key) -> Json { return self()->m_data.value(key); });
  callbacks.registerCallback("data", [self]() -> Json { return self()->m_data; });

  callbacks.registerCallback("reportError", [self](String const& message) { self()->reportError(message); });

  return callbacks;
}

}
