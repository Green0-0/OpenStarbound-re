#pragma once

// Debug scenarios ("sandbox" manual testing mode, see doc/sandbox.md).
//
// A scenario is a `/debugscenarios/<id>/<id>.debugscenario` asset chosen from
// the title screen ("debug" button). ClientApplication owns one DebugScenario
// while a scenario runs and calls the small hooks below; with no scenario
// running nothing here exists and the client behaves exactly as normal.
//
// The scenario gets its own throwaway storage under <storage>/debug/<id>/
// (player, universe, universeclient), so the real player files and universe
// are never touched. It hosts the scenario's client-side Lua scripts, exposes
// the `scenario` callback table (also to every ScriptPane opened meanwhile)
// and any native binding tables the definition asks for.

#include "StarJson.hpp"
#include "StarLua.hpp"
#include "StarLuaComponents.hpp"
#include "StarWarping.hpp"
#include "StarVector.hpp"
#include "StarDebugScenarioSelect.hpp"

namespace Star {

class ClientApplication;
STAR_CLASS(UniverseClient);
STAR_CLASS(UniverseServer);
STAR_CLASS(WorldPainter);
STAR_CLASS(MainInterface);
STAR_CLASS(Player);
STAR_CLASS(PlayerStorage);
STAR_CLASS(Statistics);
STAR_CLASS(WorldServer);
STAR_CLASS(DebugScenario);

// Everything a native binding factory may need. Built when the scenario's
// client starts (after the MainInterface exists); stays valid for the whole
// scenario. Bindings are re-created on every scenario launch.
struct DebugScenarioContext {
  ClientApplication* app;            // may be used only by files in source/client
  UniverseClientPtr universeClient;
  UniverseServerPtr universeServer;  // local singleplayer server
  WorldPainterPtr worldPainter;
  MainInterfacePtr mainInterface;
  Json definition;                   // the .debugscenario file
};

typedef function<LuaCallbacks(DebugScenarioContext const&)> DebugBindingFactory;

// name -> factory. The built-in bindings are registered in
// registerBuiltinDebugScenarioBindings() (StarDebugScenario.cpp); future
// engine features add their line there.
void registerDebugScenarioBinding(String const& name, DebugBindingFactory factory);
StringList debugScenarioBindingNames();

class DebugScenario : public std::enable_shared_from_this<DebugScenario> {
public:
  // What ClientApplication should do after update().
  struct Action {
    enum Type { None, Exit, Restart, Error };
    Type type = None;
    String message;
  };

  // definition: as returned by normalizeDebugScenario (StarDebugScenarioSelect.hpp).
  // selectedPlayer: the player picked on the character selection screen when
  // the definition has player.mode "select" (the player is copied, the
  // original is never saved by the scenario).
  DebugScenario(ClientApplication* app, Json definition, PlayerPtr selectedPlayer);
  ~DebugScenario();

  Json const& definition() const;
  String id() const;
  PlayerPtr selectedPlayer() const;

  // ---- hooks called by ClientApplication ----
  // Before entering SinglePlayer: wipes / creates the scenario storage, builds
  // the player and swaps the app's PlayerStorage / Statistics / UniverseClient
  // for scenario-owned ones. Throws on bad definitions.
  void install();
  PlayerPtr player() const;
  String universeStorageDirectory() const;
  // After the MainInterface was created: registers `scenario` and the
  // requested bindings in the client LuaRoot (reaches every ScriptPane).
  void clientStarted();
  // Before UniverseClient::update: spectator controls.
  void preUpdate(float dt);
  // After UniverseClient::update: setup phases and host scripts.
  Action update(float dt);
  // In ClientApplication::updateCamera. Returns true if the camera was set.
  bool overrideCamera();
  bool spectator() const;
  // Start of the return-to-title teardown (world still alive): uninit scripts.
  void stop();
  // End of the teardown: give the app its normal storage objects back.
  void uninstall();

private:
  typedef LuaUpdatableComponent<LuaBaseComponent> HostScript;
  typedef LuaWorldComponent<LuaBaseComponent> ServerScript;

  enum class Phase { Connecting, Warping, Settling, Running };

  String storagePath(String const& sub) const;
  PlayerPtr buildPlayer();
  bool playerReady() const;
  bool atTargetWorld() const;
  Maybe<WarpAction> resolveWarp(Json const& spec, bool setTarget);
  void playerArrived();
  void startHostScripts();
  void reportError(String const& message);
  void setSpectator(bool spectator);
  void setHudVisible(bool visible);
  void applyHudVisibility();
  Vec2F clampToWorld(Vec2F pos) const;
  Json serverCall(String const& function, LuaVariadic<Json> const& args);
  DebugScenarioContext makeContext() const;
  LuaCallbacks makeScenarioCallbacks();

  ClientApplication* m_app;
  Json m_definition;
  PlayerPtr m_selectedPlayer;

  // Scenario-owned replacements and the app's originals they stand in for.
  PlayerPtr m_player;
  PlayerStoragePtr m_playerStorage;
  StatisticsPtr m_statistics;
  UniverseClientPtr m_universeClient;
  PlayerStoragePtr m_savedPlayerStorage;
  StatisticsPtr m_savedStatistics;
  UniverseClientPtr m_savedUniverseClient;
  Json m_savedZoomLevel;
  bool m_installed = false;

  Phase m_phase = Phase::Connecting;
  double m_phaseTime = 0;
  int m_settleTicks = 0;
  Maybe<WarpAction> m_targetWarp;
  String m_targetWorldPrefix;
  bool m_warpSent = false;

  shared_ptr<HostScript> m_hostScript;
  bool m_hostErrorReported = false;
  // Server contexts live in a WorldServer's LuaRoot. They are only touched
  // under that world's lock and are dropped after the universe server has
  // been stopped (see ClientTestMode for the same rule).
  struct ServerContext {
    WorldServer* world;
    String worldId;
    shared_ptr<ServerScript> script;
  };
  List<ServerContext> m_serverContexts;

  Action m_pendingAction;
  Maybe<Vec2F> m_cameraOverride;
  bool m_spectator = false;
  bool m_spectatorOwnsCamera = false;
  bool m_hudVisible = true;   // what the scenario asked for
  Maybe<bool> m_fullBright;   // scenario.setFullBright; re-applied every tick (a new world resets it)
  bool m_hudHidden = false;   // whether the HUD panes are currently dismissed by us
  Maybe<String> m_lastWorld;
  JsonObject m_data;
};

}
