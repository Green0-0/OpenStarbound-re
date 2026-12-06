#pragma once

// sbtest client test mode (see testing/DESIGN.md section 9 and testing/docs/client.md).
//
// Active only when the environment variable SBTEST_CLIENT_CONFIG names a JSON
// config file. ClientApplication owns one ClientTestMode in that case and calls
// the small hooks below; with the variable unset nothing here is constructed
// and the client behaves exactly as normal.
//
// The test mode boots straight into singleplayer (or connects to a server)
// with a fixture player, warps to the configured world, then hosts the
// scenario in a dedicated Lua context (/sbtest/lua/client_host.lua) that
// gets a `testing` callback table (DESIGN.md section 4 plus client extras).

#include "StarJson.hpp"
#include "StarInputEvent.hpp"
#include "StarImage.hpp"
#include "StarWarping.hpp"
#include "StarLuaComponents.hpp"
#include "StarLogging.hpp"

#include <atomic>
#include <thread>
#include <mutex>

namespace Star {

class ClientApplication;
STAR_CLASS(WorldServer);

class ClientTestMode {
public:
  // Returns the config path when test mode is requested.
  static Maybe<String> configPathFromEnvironment();

  // Reads the config file. Never throws: config errors are recorded and
  // reported as a setup error once the output directory is known.
  ClientTestMode(ClientApplication* app, String const& configPath);
  ~ClientTestMode();

  // ---- hooks called by ClientApplication ----
  // After Root is constructed: apply configuration overrides.
  void rootLoaded();
  // Root (or anything during startup) failed: write result.json, exit 3.
  [[noreturn]] void startupFailed(String const& message);
  // Title state reached: create fixture player and enter the game.
  void titleReached();
  // ClientApplication::setError was called.
  void clientError(String const& message);
  // Start of ClientApplication::update(): feeds injected input events.
  void preUpdate();
  // End of ClientApplication::updateRunning().
  void update(float dt);
  // Inside ClientApplication::render(): after the world (before any UI) and
  // at the very end of the frame.
  void renderWorldDone();
  void renderFrameDone();
  // Called around update()/render() for CPU cost stats.
  void markUpdateCost(int64_t micros);
  void markRenderCost(int64_t micros);
  // Overrides the camera when the scenario locked it. Returns true if handled.
  bool overrideCamera();
  // End of ClientApplication::shutdown(): exits the process with the result code.
  void shutdownDone();

  bool finished() const;
  // True when shutdown may skip the graceful teardown (config fastExit, default true).
  bool fastExit() const;

private:
  typedef LuaUpdatableComponent<LuaBaseComponent> HostScript;
  typedef LuaWorldComponent<LuaBaseComponent> WorldBridgeScript;

  enum class Phase { Boot, Title, Connecting, Warping, Settling, Running, Finished };
  static char const* phaseName(Phase phase);

  struct ScreenshotRequest {
    int id;
    String name;
    String relPath;
    String absPath;
    bool ui;
  };

  struct CountingLogSink : LogSink {
    std::atomic<int> errors{0};
    std::atomic<int> warnings{0};
    void log(char const* msg, LogLevel level) override;
  };

  void setupError(String const& message);
  void writeResult(Json result, int exitCode, bool includePerf = true);
  void requestQuit();
  void writeJsonFile(String const& relPath, Json const& json);
  void appendEvent(Json const& event);
  double wallClock() const;
  void startWatchdog();

  Json worldSpec() const;
  Maybe<WarpToWorld> resolveWarp(Json const& spec, String& error);
  bool atTargetWorld() const;
  bool playerReady() const;
  void beginSettling();
  void startScenario();
  void applyWorldSettings();

  LuaCallbacks makeTestingCallbacks();
  Json screenshotRequest(String const& path, Json const& opts);
  void captureScreenshots(bool uiLayer);
  void queueInput(Json const& event);
  Maybe<InputEvent> parseInputEvent(Json const& event);
  Vec2F screenFromJson(Json const& event);
  Json perfStats() const;
  Json playerState() const;
  Json cameraState() const;
  Json worldCall(String const& name, Json const& args);
  bool paneOp(String const& name, String const& op);
  Json equip(Json const& item, Maybe<int> barIndex);

  ClientApplication* m_app;
  String m_configPath;
  Json m_config;
  Maybe<String> m_configError;
  String m_outDir;
  int64_t m_startMicros;

  Phase m_phase = Phase::Boot;
  int m_phaseTicks = 0;
  double m_phaseStartWall = 0;
  Maybe<WarpToWorld> m_targetWarp;
  String m_targetWorldPrefix;
  bool m_warpSent = false;
  int m_settleTicks = 0;
  int m_settleTarget = 60;
  Json m_worldSpec;

  shared_ptr<HostScript> m_hostScript;
  // Bridge contexts live in a WorldServer's LuaRoot. They are only ever touched
  // under that world's lock and never destroyed before exit (destroying them
  // off the world thread could race the world's Lua engine).
  List<pair<WorldServer*, shared_ptr<WorldBridgeScript>>> m_worldBridges;
  Maybe<String> m_worldBridgeId;

  List<InputEvent> m_inputQueue;
  Maybe<Vec2F> m_stickyAimWorld;
  Vec2F m_lastMouseScreen;

  int m_nextShotId = 1;
  List<ScreenshotRequest> m_pendingShots;
  JsonObject m_shotResults;

  Maybe<Vec2F> m_cameraOverride;
  Maybe<double> m_frozenUniverseTime;

  // perf
  List<double> m_frameIntervals;
  List<double> m_updateCosts;
  List<double> m_renderCosts;
  int64_t m_lastFrameMicros = 0;
  int64_t m_perfStartMicros = 0;
  uint64_t m_frameCount = 0;
  uint64_t m_updateCount = 0;

  double m_firstTickWall = -1;
  double m_worldReadyWall = -1;
  double m_bootDoneWall = -1;

  shared_ptr<CountingLogSink> m_logSink;

  std::mutex m_resultMutex;
  std::atomic<bool> m_finished{false};
  std::atomic<int> m_exitCode{0};
  std::atomic<double> m_finishedWall{-1};
  double m_wallTimeout = 600;
  std::thread m_watchdog;
  std::atomic<bool> m_stopWatchdog{false};
};

}
