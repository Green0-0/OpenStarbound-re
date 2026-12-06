#include "StarDebugWorldgenBindings.hpp"
#include "StarDebugWorldMap.hpp"
#include "StarUniverseServer.hpp"
#include "StarUniverseClient.hpp"
#include "StarClientContext.hpp"
#include "StarWorldServer.hpp"
#include "StarWorldParameters.hpp"
#include "StarWorldTemplate.hpp"
#include "StarSkyParameters.hpp"
#include "StarCanvasWidget.hpp"
#include "StarRoot.hpp"
#include "StarAssets.hpp"
#include "StarBiomeDatabase.hpp"
#include "StarLiquidsDatabase.hpp"
#include "StarMaterialDatabase.hpp"
#include "StarKarstCave.hpp"
#include "StarWormCave.hpp"
#include "StarRidgeBlocksSelector.hpp"
#include "StarJsonExtra.hpp"
#include "StarRandom.hpp"
#include "StarLexicalCast.hpp"
#include "StarLogging.hpp"
#include "StarTime.hpp"

namespace Star {

namespace {

// Canvas image names ("runtime:" + name) the maps are published under.
String const MapImageName = "debugworldgen.map";
String const DetailImageName = "debugworldgen.detail";
String const LiveMapImageName = "debugworldgen.live";

// Minimum time between two partial images of a running render.
int64_t const PartialPublishInterval = 150;

// One render target: a runtime image and the job rendering into it.
struct MapSlot {
  explicit MapSlot(String name) : imageName(std::move(name)) {}

  String imageName;
  shared_ptr<DebugWorldMapJob> job;
  uint64_t id = 0;
  String state = "none"; // none | rendering | done | error
  // Describes the published image (also while a new render runs and has
  // not published anything yet).
  Json info;
  Maybe<String> error;
  ImageConstPtr published;
  uint64_t publishedVersion = 0;
  int64_t publishedAt = 0;

  void publish(ImageConstPtr image, Json newInfo) {
    CanvasWidget::setRuntimeImage(imageName, image);
    published = std::move(image);
    info = std::move(newInfo);
  }

  void clear() {
    job.reset(); // cancels and joins
    state = "none";
    info = Json();
    error.reset();
    published.reset();
    CanvasWidget::removeRuntimeImage(imageName);
  }

  // Called from the Lua (client) thread: publishes finished or partial
  // results; textures are created lazily by the canvas.
  void poll() {
    if (!job)
      return;
    if (job->done()) {
      if (auto e = job->error()) {
        state = "error";
        error = e;
      } else {
        publish(job->image(), job->info());
        state = "done";
        error.reset();
      }
      job.reset();
      return;
    }
    int64_t now = Time::monotonicMilliseconds();
    if (job->version() != publishedVersion && now - publishedAt >= PartialPublishInterval) {
      Json jobInfo = job->info();
      uint64_t version = 0;
      auto image = job->snapshot(&version);
      if (image && jobInfo.isType(Json::Type::Object)) {
        publish(image, jobInfo);
        publishedVersion = version;
        publishedAt = now;
      }
    }
  }

  void start(shared_ptr<DebugWorldMapJob> newJob) {
    job.reset(); // cancels and joins a previous render
    job = std::move(newJob);
    ++id;
    state = "rendering";
    error.reset();
    publishedVersion = 0;
    publishedAt = 0;
  }

  Json status() const {
    JsonObject result = info.isType(Json::Type::Object) ? info.toObject() : JsonObject();
    result["id"] = id;
    result["state"] = state;
    result["progress"] = job ? job->progress() : (state == "done" ? 1.0f : 0.0f);
    result["image"] = CanvasWidget::RuntimeImagePrefix + imageName;
    result["hasImage"] = (bool)published;
    if (error)
      result["error"] = *error;
    return result;
  }
};

struct DebugWorldgenState {
  weak_ptr<UniverseClient> client;
  weak_ptr<UniverseServer> server;
  // Instance world name the generated worlds are registered under.
  String instanceName;

  Json current; // last generated world, null before the first
  uint64_t generation = 0;

  // WorldTemplates of the world last rendered, reused across renders.
  DebugWorldMapTemplatePoolPtr pool;
  MapSlot overview{MapImageName};
  MapSlot detail{DetailImageName};

  DebugWorldMapPalette livePalette;
  StringMap<JsonArray> optionCache;

  ~DebugWorldgenState() {
    overview.clear();
    detail.clear();
    pool.reset();
    CanvasWidget::removeRuntimeImage(LiveMapImageName);
    if (auto s = server.lock())
      s->removeRuntimeInstanceWorld(instanceName);
  }
};
typedef shared_ptr<DebugWorldgenState> DebugWorldgenStatePtr;

Json okResult(JsonObject fields = {}) {
  fields["ok"] = true;
  return fields;
}

Json errorResult(String const& error) {
  return JsonObject{{"ok", false}, {"error", error}};
}

String errorText(std::exception const& e) {
  return strf("{}", outputException(e, false));
}

// Seeds travel through Lua, so random seeds stay below 2^52 to survive
// double conversion. Strings are accepted for exact large seeds.
uint64_t seedFromJson(Json const& v) {
  if (v.isNull())
    return Random::randu64() >> 12;
  if (v.isType(Json::Type::String))
    return lexicalCast<uint64_t>(v.toString().trim());
  if (v.isType(Json::Type::Float))
    return (uint64_t)std::max(0.0, v.toDouble());
  return v.toUInt();
}

StringList sortedKeys(Json const& object) {
  StringList keys;
  if (object.isType(Json::Type::Object))
    keys = object.toObject().keys();
  keys.sort();
  return keys;
}

StringList scanNames(StringList const& extensions, function<String(Json const&)> nameOf) {
  auto assets = Root::singleton().assets();
  StringSet names;
  for (auto const& extension : extensions) {
    for (auto const& path : assets->scanExtension(extension)) {
      try {
        auto name = nameOf(assets->json(path));
        if (!name.empty())
          names.add(name);
      } catch (std::exception const&) {
      }
    }
  }
  StringList result = names.values();
  result.sort();
  return result;
}

// Every option source the UI can browse. All lists come from the loaded
// assets / databases (vanilla + mods), nothing is hardcoded except the world
// kinds, which mirror the engine's VisitableWorldParameters types.
StringList optionCategories() {
  return {"worldKinds", "planetTypes", "planetSizes", "regionTypes", "dungeonWorlds", "biomes", "weathers",
      "liquids", "materials", "mods", "terrainSelectors", "dungeons", "mapModes"};
}

JsonArray computeOptions(String const& category) {
  auto& root = Root::singleton();
  auto assets = root.assets();
  StringList list;
  if (category == "worldKinds") {
    list = {"terrestrial", "asteroids", "floatingdungeon"};
  } else if (category == "planetTypes") {
    list = sortedKeys(assets->json("/terrestrial_worlds.config:planetTypes"));
  } else if (category == "planetSizes") {
    list = sortedKeys(assets->json("/terrestrial_worlds.config:planetSizes"));
  } else if (category == "regionTypes") {
    list = sortedKeys(assets->json("/terrestrial_worlds.config:regionTypes"));
  } else if (category == "dungeonWorlds") {
    list = sortedKeys(assets->json("/dungeon_worlds.config"));
  } else if (category == "biomes") {
    list = root.biomeDatabase()->biomeNames();
  } else if (category == "weathers") {
    list = root.biomeDatabase()->weatherNames();
  } else if (category == "liquids") {
    list = root.liquidsDatabase()->liquidNames();
  } else if (category == "materials") {
    list = root.materialDatabase()->materialNames();
  } else if (category == "mods") {
    list = root.materialDatabase()->modNames();
  } else if (category == "terrainSelectors") {
    // Same file types TerrainDatabase loads.
    list = scanNames({"terrain", KarstCaveSelector::Name, WormCaveSelector::Name, RidgeBlocksSelector::Name},
        [](Json const& j) { return j.getString("name", ""); });
  } else if (category == "dungeons") {
    list = scanNames({"dungeon"}, [](Json const& j) { return j.query("metadata.name", "").toString(); });
  } else if (category == "mapModes") {
    for (auto const& p : DebugWorldMapModeNames)
      list.append(p.second);
  } else {
    throw StarException(strf("unknown option category '{}'", category));
  }
  list.sort();
  return jsonFromStringList(list).toArray();
}

WorldTemplatePtr buildTemplate(Json const& parameters, uint64_t seed) {
  auto worldParameters = diskLoadVisitableWorldParameters(parameters);
  if (!worldParameters)
    throw StarException("no world parameters given");
  return make_shared<WorldTemplate>(worldParameters, SkyParameters(), seed);
}

Json describeTemplate(WorldTemplatePtr const& worldTemplate) {
  auto parameters = worldTemplate->worldParameters();
  JsonObject summary{
    {"worldSize", jsonFromVec2U(worldTemplate->size())},
    {"type", WorldParametersTypeNames.getRight(parameters->type())},
    {"typeName", parameters->typeName},
    {"threatLevel", parameters->threatLevel},
    {"gravity", parameters->gravity},
    {"surfaceLevel", worldTemplate->surfaceLevel()},
    {"undergroundLevel", worldTemplate->undergroundLevel()},
    {"worldName", worldTemplate->worldName()}};
  if (auto terrestrial = as<TerrestrialWorldParameters>(parameters)) {
    JsonArray layers;
    auto addLayer = [&](String const& name, TerrestrialWorldParameters::TerrestrialLayer const& layer) {
      layers.append(JsonObject{
        {"name", name},
        {"minHeight", layer.layerMinHeight},
        {"baseHeight", layer.layerBaseHeight},
        {"biome", layer.primaryRegion.biome},
        {"secondaryRegions", (unsigned)layer.secondaryRegions.size()},
        {"dungeons", jsonFromStringList(layer.dungeons)}});
    };
    addLayer("space", terrestrial->spaceLayer);
    addLayer("atmosphere", terrestrial->atmosphereLayer);
    addLayer("surface", terrestrial->surfaceLayer);
    addLayer("subsurface", terrestrial->subsurfaceLayer);
    for (size_t i = 0; i < terrestrial->undergroundLayers.size(); ++i)
      addLayer(strf("underground{}", i + 1), terrestrial->undergroundLayers[i]);
    addLayer("core", terrestrial->coreLayer);
    summary["layers"] = layers;
    summary["primaryBiome"] = terrestrial->primaryBiome;
  }
  return summary;
}

Json mapStatus(DebugWorldgenStatePtr const& state) {
  if (state->server.expired() && state->client.expired()) {
    // The scenario's universe is gone but a script still holds this table:
    // release the renders and images now rather than when the script dies.
    state->overview.clear();
    state->detail.clear();
    state->pool.reset();
    CanvasWidget::removeRuntimeImage(LiveMapImageName);
  }
  state->overview.poll();
  state->detail.poll();
  JsonObject result = state->overview.status().toObject();
  result["liveImage"] = CanvasWidget::RuntimeImagePrefix + LiveMapImageName;
  result["detail"] = state->detail.status();
  return result;
}

Maybe<RectI> regionFromJson(Json const& v) {
  if (v.isNull())
    return {};
  if (v.isType(Json::Type::Array) && v.size() == 4) {
    RectI r((int)std::floor(v.getDouble(0)), (int)std::floor(v.getDouble(1)), (int)std::ceil(v.getDouble(2)), (int)std::ceil(v.getDouble(3)));
    if (r.width() > 0 && r.height() > 0)
      return r;
  }
  throw StarException(strf("invalid region {} (expected [x0, y0, x1, y1])", v.repr()).c_str());
}
}

LuaCallbacks makeDebugWorldgenCallbacks(DebugScenarioContext const& ctx) {
  auto state = make_shared<DebugWorldgenState>();
  state->client = ctx.universeClient;
  state->server = ctx.universeServer;
  state->instanceName = ctx.definition.query("config.instanceName", "sandbox_debugworldgen").toString();

  LuaCallbacks callbacks;

  // --- option sources -------------------------------------------------------

  callbacks.registerCallback("optionCategories", []() -> Json {
    return jsonFromStringList(optionCategories());
  });

  callbacks.registerCallback("options", [state](String const& category) -> Json {
    if (auto cached = state->optionCache.ptr(category))
      return *cached;
    JsonArray list;
    try {
      list = computeOptions(category);
    } catch (std::exception const& e) {
      Logger::warn("DebugWorldgen: cannot list options '{}': {}", category, outputException(e, false));
    }
    state->optionCache[category] = list;
    return list;
  });

  callbacks.registerCallback("liquidId", [](String const& name) -> Maybe<int> {
    auto liquids = Root::singleton().liquidsDatabase();
    if (!liquids->isLiquidName(name))
      return {};
    return (int)liquids->liquidId(name);
  });

  callbacks.registerCallback("liquidName", [](int id) -> Maybe<String> {
    if (id < 0 || id > 255)
      return {};
    auto liquids = Root::singleton().liquidsDatabase();
    if (!liquids->liquidSettings((LiquidId)id))
      return {};
    return liquids->liquidName((LiquidId)id);
  });

  callbacks.registerCallback("randomSeed", []() -> Json {
    return Json(Random::randu64() >> 12);
  });

  // --- parameters -------------------------------------------------------------

  // spec: {kind = "terrestrial"|"asteroids"|"floatingdungeon", planetType, planetSize, dungeonWorld, seed}
  // -> {ok, parameters (stored VisitableWorldParameters), seed, summary} | {ok = false, error}
  callbacks.registerCallback("defaultParameters", [](Json const& spec) -> Json {
    try {
      String kind = spec.getString("kind", "terrestrial").toLower();
      uint64_t seed = seedFromJson(spec.get("seed", Json()));
      VisitableWorldParametersPtr parameters;
      if (kind == "terrestrial")
        parameters = generateTerrestrialWorldParameters(spec.getString("planetType"), spec.getString("planetSize"), seed);
      else if (kind == "asteroids")
        parameters = generateAsteroidsWorldParameters(seed);
      else if (kind == "floatingdungeon")
        parameters = generateFloatingDungeonWorldParameters(spec.getString("dungeonWorld"));
      else
        return errorResult(strf("unknown world kind '{}'", kind));
      return okResult({{"parameters", diskStoreVisitableWorldParameters(parameters)}, {"seed", seed}});
    } catch (std::exception const& e) {
      return errorResult(errorText(e));
    }
  });

  // Builds a WorldTemplate from the parameters (+ optional overrides merged on
  // top) to check them. -> {ok, parameters (normalized by a store/load round
  // trip: fields the engine ignores disappear), summary} | {ok = false, error}
  callbacks.registerCallback("validate", [](Json const& parameters, Maybe<Json> const& overrides, Maybe<Json> const& seed) -> Json {
    try {
      Json merged = overrides && overrides->isType(Json::Type::Object) ? jsonMerge(parameters, *overrides) : parameters;
      auto worldTemplate = buildTemplate(merged, seedFromJson(seed.value(Json(0))));
      return okResult({
        {"parameters", diskStoreVisitableWorldParameters(worldTemplate->worldParameters())},
        {"summary", describeTemplate(worldTemplate)}});
    } catch (std::exception const& e) {
      return errorResult(errorText(e));
    }
  });

  // --- world creation -------------------------------------------------------

  // request: {parameters (required), overrides, seed, spawningEnabled = false,
  //   worldProperties = {}, skyParameters, spawn = [x, y], warp = true, animate = false}
  // Registers the parameters as a runtime instance world on the local server
  // and warps the player to a fresh instance of it (new uuid every call; the
  // previous generated world expires once the player has left it).
  // -> {ok, worldId, warp, generation, seed, summary} | {ok = false, error}
  callbacks.registerCallback("generate", [state](Json const& request) -> Json {
    auto server = state->server.lock();
    auto client = state->client.lock();
    if (!server || !client)
      return errorResult("world generation needs the local singleplayer server");
    try {
      Json parameters = request.get("parameters", Json());
      if (parameters.isNull())
        return errorResult("no parameters given");
      if (auto overrides = request.opt("overrides"); overrides && overrides->isType(Json::Type::Object))
        parameters = jsonMerge(parameters, *overrides);
      uint64_t seed = seedFromJson(request.get("seed", Json()));

      // Validate here so errors reach the UI instead of failing on the server.
      auto worldTemplate = buildTemplate(parameters, seed);
      Json normalized = diskStoreVisitableWorldParameters(worldTemplate->worldParameters());

      JsonObject config{
        {"worldParameters", normalized},
        {"seed", seed},
        {"persistent", false},
        {"tempWorldDeleteTime", 0},
        {"spawningEnabled", request.getBool("spawningEnabled", false)},
        {"skyFromWorldParameters", true},
        // instanceWorldPromise overwrites these two from the definition
        {"beamUpRule", normalized.getString("beamUpRule", "Surface")},
        {"disableDeathDrops", normalized.getBool("disableDeathDrops", false)},
        {"worldProperties", request.get("worldProperties", JsonObject())}};
      if (auto sky = request.opt("skyParameters"); sky && !sky->isNull()) {
        (void)SkyParameters(*sky); // throws on malformed sky config
        config["skyParameters"] = *sky;
      }
      server->setRuntimeInstanceWorld(state->instanceName, config);

      SpawnTarget spawn;
      if (auto s = request.opt("spawn"); s && !s->isNull())
        spawn = SpawnTargetPosition(jsonToVec2F(*s));
      WorldId worldId = InstanceWorldId(state->instanceName, Uuid());
      WarpAction action = WarpToWorld(worldId, spawn);
      if (request.getBool("warp", true))
        client->warpPlayer(action, request.getBool("animate", false), "default", false);

      ++state->generation;
      auto summary = describeTemplate(worldTemplate);
      state->current = JsonObject{
        {"worldId", printWorldId(worldId)},
        {"warp", printWarpAction(action)},
        {"parameters", normalized},
        {"seed", seed},
        {"generation", state->generation},
        {"worldSize", summary.get("worldSize")},
        {"summary", summary}};
      Logger::info("DebugWorldgen: generating {} (seed {})", printWorldId(worldId), seed);
      return okResult({
        {"worldId", printWorldId(worldId)},
        {"warp", printWarpAction(action)},
        {"generation", state->generation},
        {"seed", seed},
        {"summary", summary}});
    } catch (std::exception const& e) {
      return errorResult(errorText(e));
    }
  });

  // -> the last generate() result plus parameters and inGeneratedWorld, or nil
  callbacks.registerCallback("currentWorld", [state]() -> Json {
    if (state->current.isNull())
      return {};
    bool inWorld = false;
    if (auto client = state->client.lock())
      inWorld = printWorldId(client->playerWorld()) == state->current.getString("worldId");
    return state->current.set("inGeneratedWorld", inWorld);
  });

  // --- maps -------------------------------------------------------------------

  // opts: {mode = "terrain"|"material"|"structure"|"biome" (default "terrain"),
  //   maxWidth = 1024, maxHeight = 1024, step (tiles per pixel, 0 = fit),
  //   samples = 1 (1..4 samples per pixel and axis, averaged),
  //   threads = 0 (auto: processors - 2, at most 6),
  //   region = {x0, y0, x1, y1} (tiles; x may lie outside the world and wraps),
  //   background = {r, g, b, a} (composited under every pixel),
  //   parameters + seed (default: those of the overview map, else the current world)}
  // Without 'region' renders the whole-world overview into status.image;
  // with 'region' renders a detail map of that region into status.detail.image
  // (the overview keeps its image; a new overview of another world clears
  // the detail). Renders in the background from WorldTemplates (no dungeons /
  // microdungeons: those are placed during sector generation) and publishes
  // partial images while rendering. Poll mapStatus().
  // -> {ok, id, target = "overview"|"detail"} | {ok = false, error}
  callbacks.registerCallback("renderMap", [state](Maybe<Json> const& maybeOpts) -> Json {
    Json opts = maybeOpts.value(JsonObject());
    if (!opts.isType(Json::Type::Object))
      opts = JsonObject();
    try {
      auto region = regionFromJson(opts.get("region", Json()));
      bool isDetail = region.isValid();

      Json parameters;
      uint64_t seed = 0;
      if (opts.contains("parameters") && !opts.get("parameters").isNull()) {
        parameters = opts.get("parameters");
        seed = opts.contains("seed") ? seedFromJson(opts.get("seed")) : (state->current.isNull() ? 0 : state->current.getUInt("seed", 0));
      } else if (isDetail && state->pool) {
        parameters = state->pool->worldParameters();
        seed = state->pool->seed();
      } else if (!state->current.isNull()) {
        parameters = state->current.get("parameters");
        seed = opts.contains("seed") ? seedFromJson(opts.get("seed")) : state->current.getUInt("seed", 0);
      }
      if (parameters.isNull())
        return errorResult("nothing generated yet and no parameters given");

      DebugWorldMapJob::Settings settings;
      settings.mode = DebugWorldMapModeNames.getLeft(opts.getString("mode", "terrain"));
      settings.maxWidth = opts.getUInt("maxWidth", 1024);
      settings.maxHeight = opts.getUInt("maxHeight", 1024);
      settings.step = opts.getUInt("step", 0);
      settings.samples = opts.getUInt("samples", 1);
      settings.threads = opts.getUInt("threads", 0);
      settings.region = region;
      if (auto background = opts.opt("background"); background && !background->isNull())
        settings.background = jsonToColor(*background).toRgba();

      bool sameWorld = state->pool && state->pool->matches(parameters, seed);
      auto pool = sameWorld ? state->pool : make_shared<DebugWorldMapTemplatePool>(parameters, seed);

      if (isDetail) {
        // Stop the previous render first so its WorldTemplates return to the
        // pool before the new workers ask for theirs.
        state->detail.job.reset();
        state->detail.start(make_shared<DebugWorldMapJob>(pool, settings));
        if (!sameWorld)
          state->pool = pool;
        return okResult({{"id", state->detail.id}, {"target", "detail"}});
      }

      if (!sameWorld) {
        // Another world: the detail map no longer matches.
        state->detail.clear();
        state->pool = pool;
      }
      // The previous overview of the same world is the starting picture the
      // new render paints over (when the image size matches).
      ImageConstPtr initial = sameWorld ? state->overview.published : ImageConstPtr();
      state->overview.job.reset();
      state->overview.start(make_shared<DebugWorldMapJob>(pool, settings, initial));
      return okResult({{"id", state->overview.id}, {"target", "overview"}});
    } catch (std::exception const& e) {
      return errorResult(errorText(e));
    }
  });

  // -> {id, state = none|rendering|done|error, progress, error, image, hasImage,
  //     liveImage, worldSize, imageSize, step, samples, mode, region = [x0, y0, x1, y1],
  //     legend = [{name, color, samples}], milliseconds,
  //     detail = {id, state, progress, error, image, hasImage, imageSize, step, region, mode, ...}}
  // Describes the overview image as published right now (partial images are
  // published while rendering: imageSize / step / region switch to the new
  // render's with its first partial image; legend and milliseconds come when
  // it is done). 'image' is a canvas texture name: canvas:drawImageRect(status.image, ...).
  callbacks.registerCallback("mapStatus", [state]() -> Json {
    return mapStatus(state);
  });

  // which: "overview" | "detail" | nil (both). Cancelling keeps the
  // published (possibly partial) image.
  callbacks.registerCallback("cancelMap", [state](Maybe<String> const& which) {
    auto cancel = [](MapSlot& slot) {
      if (slot.job) {
        slot.job.reset();
        slot.state = slot.published ? "done" : "none";
      }
    };
    if (!which || *which == "overview")
      cancel(state->overview);
    if (!which || *which == "detail")
      cancel(state->detail);
  });

  // Drops the detail map and its image.
  callbacks.registerCallback("clearDetailMap", [state]() {
    state->detail.clear();
  });

  // opts: {step (default: the overview map's step), mode (default: the
  // overview's), region = {x0, y0, x1, y1} (default: whole world)}
  // Synchronously samples the actually generated tiles of the server's active
  // sectors of the player's current world (dungeons etc. included) into the
  // "liveImage" runtime image, laid out like a template map of the same
  // region and step (inactive sectors and open cells transparent).
  // -> {ok, image, sectors, step, imageSize, region, worldId} | {ok = false, error}
  callbacks.registerCallback("renderLiveMap", [state](Maybe<Json> const& maybeOpts) -> Json {
    Json opts = maybeOpts.value(JsonObject());
    if (!opts.isType(Json::Type::Object))
      opts = JsonObject();
    auto server = state->server.lock();
    auto client = state->client.lock();
    if (!server || !client)
      return errorResult("live maps need the local singleplayer server");
    try {
      Json overviewInfo = state->overview.info.isType(Json::Type::Object) ? state->overview.info : Json(JsonObject());
      DebugWorldMapJob::Settings settings;
      settings.mode = DebugWorldMapModeNames.getLeft(opts.getString("mode", overviewInfo.getString("mode", "terrain")));
      unsigned step = opts.getUInt("step", overviewInfo.getUInt("step", 0));
      auto region = regionFromJson(opts.get("region", Json()));

      ImagePtr image;
      unsigned sectors = 0;
      String worldId;
      RectI covered;
      auto connectionId = client->clientContext()->connectionId();
      bool ran = server->executeForClient(connectionId, [&](WorldServer* world, PlayerPtr) {
        worldId = world->worldId();
        Vec2U worldSize = world->geometry().size();
        RectI r = region.value(RectI(0, 0, worldSize[0], worldSize[1]));
        if (step == 0)
          step = DebugWorldMapJob::stepFor(Vec2U(r.width(), r.height()), settings);
        tie(image, sectors) = renderDebugLiveWorldMap(world, r, step, settings.mode, state->livePalette);
        r.setYMin(clamp<int>(r.yMin(), 0, worldSize[1]));
        covered = RectI::withSize(r.min(), Vec2I(image->size()[0] * step, image->size()[1] * step));
      });
      if (!ran || !image)
        return errorResult("player is not in a server world yet");
      CanvasWidget::setRuntimeImage(LiveMapImageName, image);
      return okResult({
        {"image", CanvasWidget::RuntimeImagePrefix + LiveMapImageName},
        {"sectors", sectors},
        {"step", step},
        {"imageSize", jsonFromVec2U(image->size())},
        {"region", jsonFromRectI(covered)},
        {"worldId", worldId}});
    } catch (std::exception const& e) {
      return errorResult(errorText(e));
    }
  });

  return callbacks;
}

}
