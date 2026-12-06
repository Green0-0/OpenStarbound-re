#pragma once

#include "StarImage.hpp"
#include "StarThread.hpp"
#include "StarJson.hpp"
#include "StarBiMap.hpp"
#include "StarMap.hpp"
#include "StarRect.hpp"
#include "StarMaterialTypes.hpp"
#include "StarLiquidTypes.hpp"

namespace Star {

STAR_CLASS(WorldServer);
STAR_CLASS(WorldTemplate);
STAR_STRUCT(VisitableWorldParameters);
STAR_CLASS(DebugWorldMapPalette);
STAR_CLASS(DebugWorldMapTemplatePool);
STAR_CLASS(DebugWorldMapJob);

// Debug tooling (worldgen debug scenario): zoomed-out overview maps of whole
// worlds or of regions of them. Not used by normal gameplay.

// Map colouring modes:
//   "terrain"   - default: solid = brightened material colour (ores shown), cave with
//                 background wall = dark wall colour, open cave = near black, sky /
//                 space = transparent, ocean liquids. Caves read as dark on bright.
//   "material"  - foreground material colour (ores shown), dimmed background walls, ocean liquids
//   "structure" - solid / background wall / open / liquid / ore, for reading cave structure
//   "biome"     - block biome hue, brightness by solid / wall / open
enum class DebugWorldMapMode { Terrain, Material, Structure, Biome };
extern EnumMap<DebugWorldMapMode> const DebugWorldMapModeNames;

// What one map sample contains.
struct DebugWorldMapCell {
  MaterialId foreground = EmptyMaterialId;
  ModId foregroundMod = NoModId;
  MaterialId background = EmptyMaterialId;
  LiquidId liquid = EmptyLiquidId;
  // Inside the terrain (below the surface), as opposed to sky / space. Only
  // known for template samples; live samples leave it false.
  bool terrain = false;
  // Only used by the biome mode.
  Vec4B biomeColor = Vec4B(128, 128, 128, 255);
};

// Map colours for materials, mods and liquids. Material colours come from the
// material's "particleColor" when configured, otherwise from the average
// colour of its texture, otherwise from a name hash. Not thread safe: use one
// instance per thread.
class DebugWorldMapPalette {
public:
  Vec4B material(MaterialId material);
  Vec4B mod(ModId mod);
  Vec4B liquid(LiquidId liquid);
  // Material colour brightened for the terrain mode.
  Vec4B solid(MaterialId material);
  static Vec4B hashColor(String const& name, float saturation = 0.6f, float value = 0.85f);
  static Vec4B scale(Vec4B color, float brightness);
  static Vec4B blend(Vec4B base, Vec4B over, float amount);
  // Src-over composition.
  static Vec4B over(Vec4B base, Vec4B top);

  // Colour of one cell. Open cells (sky) are fully transparent.
  Vec4B cell(DebugWorldMapMode mode, DebugWorldMapCell const& cell);

  // Fixed colours of the terrain / structure modes (also used for legends).
  static Vec4B const OpenCaveColor;
  static Vec4B const StructureSolidColor;
  static Vec4B const StructureWallColor;

private:
  Maybe<Vec4B> averageTextureColor(String const& configPath, Json const& config);

  HashMap<MaterialId, Vec4B> m_materials;
  HashMap<MaterialId, Vec4B> m_solids;
  HashMap<ModId, Vec4B> m_mods;
  HashMap<LiquidId, Vec4B> m_liquids;
};

// WorldTemplates built from one set of world parameters + seed, for render
// workers. A WorldTemplate is NOT safe to query from several threads: its
// block cache and the sector caches of its terrain selectors (karst / worm
// caves, cache selectors, island surfaces) are unsynchronized LRU caches. So
// every worker gets an instance of its own; idle instances are kept (with
// their warm caches) for the next render of the same world. Thread safe.
class DebugWorldMapTemplatePool {
public:
  // worldParameters: stored VisitableWorldParameters
  // (diskStoreVisitableWorldParameters format). Throws on invalid parameters.
  DebugWorldMapTemplatePool(Json worldParameters, uint64_t seed, size_t maxIdle = 8);

  Json const& worldParameters() const;
  uint64_t seed() const;
  Vec2U worldSize() const;
  bool matches(Json const& worldParameters, uint64_t seed) const;

  // An instance nobody else uses; built on the calling thread if none is idle.
  WorldTemplatePtr acquire();
  void release(WorldTemplatePtr worldTemplate);

private:
  Json m_worldParametersJson;
  uint64_t m_seed;
  size_t m_maxIdle;
  VisitableWorldParametersConstPtr m_parameters;

  Mutex m_mutex;
  List<WorldTemplatePtr> m_idle;
};

// Renders a map of a world (or of a region of it) from its WorldTemplate on
// background threads: one pixel per 'step' x 'step' tiles, image (0, 0) =
// bottom left of the region. Uses only the template's block info queries, so
// no sectors are generated; it therefore does NOT show dungeons,
// microdungeons, biome objects or simulated liquids, which are placed during
// actual sector generation.
//
// Work is split into units aligned to 64 x 64 tile blocks (the sector size of
// the karst / worm cave selectors, whose 16-entry sector caches thrash when a
// render sweeps whole rows), processed by several workers, each with its own
// WorldTemplate from the pool. Units are processed coarse grid first, so the
// partial image (snapshot()) covers the whole region early.
class DebugWorldMapJob {
public:
  struct Settings {
    DebugWorldMapMode mode = DebugWorldMapMode::Terrain;
    unsigned maxWidth = 1024;
    unsigned maxHeight = 1024;
    // Tiles per pixel; 0 = smallest step that fits maxWidth x maxHeight.
    unsigned step = 0;
    // Tile region to render (x may lie outside the world: it wraps); none =
    // the whole world. Y is clipped to the world.
    Maybe<RectI> region;
    // Samples per pixel along each axis (1..4), averaged; >1 makes sub-pixel
    // caves visible as darker areas instead of point-sampling noise.
    unsigned samples = 1;
    // Worker threads; 0 = auto (processors - 2, at most 6).
    unsigned threads = 0;
    // Composited under every rendered pixel (e.g. an opaque backdrop, so a
    // detail map fully covers a coarser map drawn underneath).
    Maybe<Vec4B> background;
  };

  static unsigned stepFor(Vec2U regionSize, Settings const& settings);

  // Starts rendering immediately. 'initial' (optional) is the starting
  // content of the image if it has the right size (e.g. the previous map of
  // the same world, which the new render then progressively paints over).
  DebugWorldMapJob(DebugWorldMapTemplatePoolPtr pool, Settings settings, ImageConstPtr initial = {});
  // Cancels and joins.
  ~DebugWorldMapJob();

  void cancel();

  bool done() const;
  // 0..1
  float progress() const;
  // Set when done and the render failed.
  Maybe<String> error() const;
  // Set when done and the render succeeded.
  ImageConstPtr image() const;
  // {worldSize, imageSize, step, samples, mode, region = [x0, y0, x1, y1]
  // (tiles covered by the image), threads}; null until the layout is known
  // (shortly after start). Once done also {legend = [{name, color, samples}],
  // milliseconds}.
  Json info() const;

  // Increases whenever pixels were added to the image.
  uint64_t version() const;
  // Copy of the image as rendered so far (null before the layout is known).
  ImagePtr snapshot(uint64_t* version = nullptr) const;

private:
  struct Unit {
    unsigned px0, py0, px1, py1;
  };
  struct WorkerResult {
    HashMap<uint32_t, pair<Vec4B, uint64_t>> legend;
  };

  void run();
  void work(WorkerResult& result);

  DebugWorldMapTemplatePoolPtr m_pool;
  Settings m_settings;
  ImageConstPtr m_initial;

  atomic<bool> m_cancel;
  atomic<bool> m_done;
  atomic<float> m_progress;
  atomic<uint64_t> m_version;

  // Layout, fixed before the workers start.
  Vec2U m_worldSize;
  RectI m_region;
  unsigned m_step = 1;
  unsigned m_samples = 1;
  Vec2U m_imageSize;
  List<Unit> m_units;
  atomic<size_t> m_nextUnit;
  atomic<uint64_t> m_pixelsDone;

  mutable Mutex m_imageMutex;
  ImagePtr m_image;

  mutable Mutex m_resultMutex;
  Maybe<String> m_error;
  ImageConstPtr m_result;
  Json m_info;

  ThreadFunction<void> m_thread;
};

// Samples the actually generated tiles of the currently active sectors of a
// WorldServer into an image laid out like a DebugWorldMapJob map of the same
// region and step (cells of inactive sectors and open cells are
// transparent). Shows dungeons and everything else that exists in loaded
// sectors. Must be called with the world locked / from its thread (e.g.
// inside UniverseServer::executeForClient). region: none = whole world; x may
// lie outside the world (wraps). Returns the image and the number of active
// sectors sampled.
pair<ImagePtr, unsigned> renderDebugLiveWorldMap(WorldServer* world, Maybe<RectI> region, unsigned step,
    DebugWorldMapMode mode, DebugWorldMapPalette& palette);

}
