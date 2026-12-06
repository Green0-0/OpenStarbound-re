#include "StarDebugWorldMap.hpp"
#include "StarRoot.hpp"
#include "StarAssets.hpp"
#include "StarAssetPath.hpp"
#include "StarMaterialDatabase.hpp"
#include "StarLiquidsDatabase.hpp"
#include "StarWorldParameters.hpp"
#include "StarWorldTemplate.hpp"
#include "StarSkyParameters.hpp"
#include "StarWorldServer.hpp"
#include "StarBiome.hpp"
#include "StarStaticRandom.hpp"
#include "StarColor.hpp"
#include "StarJsonExtra.hpp"
#include "StarTime.hpp"
#include "StarLogging.hpp"

namespace Star {

EnumMap<DebugWorldMapMode> const DebugWorldMapModeNames{
  {DebugWorldMapMode::Terrain, "terrain"},
  {DebugWorldMapMode::Material, "material"},
  {DebugWorldMapMode::Structure, "structure"},
  {DebugWorldMapMode::Biome, "biome"}};

static Vec4B const OpenCell = Vec4B(0, 0, 0, 0);

Vec4B const DebugWorldMapPalette::OpenCaveColor = Vec4B(6, 6, 10, 255);
Vec4B const DebugWorldMapPalette::StructureSolidColor = Vec4B(170, 170, 170, 255);
Vec4B const DebugWorldMapPalette::StructureWallColor = Vec4B(80, 62, 50, 255);

Vec4B DebugWorldMapPalette::hashColor(String const& name, float saturation, float value) {
  float hue = staticRandomFloat(name, "DebugWorldMapHue");
  return Color::hsv(hue, saturation, value).toRgba();
}

Vec4B DebugWorldMapPalette::scale(Vec4B color, float brightness) {
  return Vec4B(
    (uint8_t)clamp<float>(color[0] * brightness, 0, 255),
    (uint8_t)clamp<float>(color[1] * brightness, 0, 255),
    (uint8_t)clamp<float>(color[2] * brightness, 0, 255),
    color[3]);
}

Vec4B DebugWorldMapPalette::blend(Vec4B base, Vec4B over, float amount) {
  Vec4B result;
  for (size_t i = 0; i < 4; ++i)
    result[i] = (uint8_t)clamp<float>(base[i] + (over[i] - (float)base[i]) * amount, 0, 255);
  return result;
}

Vec4B DebugWorldMapPalette::over(Vec4B base, Vec4B top) {
  if (top[3] == 255 || base[3] == 0)
    return top;
  if (top[3] == 0)
    return base;
  float ta = top[3] / 255.0f;
  float ba = base[3] / 255.0f * (1.0f - ta);
  float a = ta + ba;
  Vec4B result;
  for (size_t i = 0; i < 3; ++i)
    result[i] = (uint8_t)clamp<float>((top[i] * ta + base[i] * ba) / a, 0, 255);
  result[3] = (uint8_t)clamp<float>(a * 255.0f + 0.5f, 0, 255);
  return result;
}

Maybe<Vec4B> DebugWorldMapPalette::averageTextureColor(String const& configPath, Json const& config) {
  if (configPath.empty() || !config.isType(Json::Type::Object))
    return {};
  try {
    auto texture = config.query("renderParameters.texture", Json());
    if (!texture.isType(Json::Type::String))
      return {};
    auto image = Root::singleton().assets()->image(AssetPath::relativeTo(configPath, texture.toString()));
    Vec4D sum = Vec4D::filled(0.0);
    double count = 0;
    Vec2U size = image->size();
    // Sparse sampling is plenty for an average.
    unsigned stride = std::max(1u, std::max(size[0], size[1]) / 64);
    for (unsigned y = 0; y < size[1]; y += stride) {
      for (unsigned x = 0; x < size[0]; x += stride) {
        Vec4B p = image->get(x, y);
        if (p[3] < 128)
          continue;
        sum += Vec4D(p[0], p[1], p[2], 255);
        count += 1;
      }
    }
    if (count <= 0)
      return {};
    sum /= count;
    return Vec4B((uint8_t)sum[0], (uint8_t)sum[1], (uint8_t)sum[2], 255);
  } catch (std::exception const& e) {
    Logger::debug("DebugWorldMap: no texture colour for '{}': {}", configPath, outputException(e, false));
    return {};
  }
}

Vec4B DebugWorldMapPalette::material(MaterialId material) {
  if (auto c = m_materials.ptr(material))
    return *c;

  auto materialDatabase = Root::singleton().materialDatabase();
  Vec4B color = Vec4B(160, 160, 160, 255); // meta materials (structure, boundary, ...)
  if (isRealMaterial(material) && materialDatabase->isValidMaterialId(material)) {
    auto config = materialDatabase->materialConfig(material).value();
    if (config.contains("particleColor"))
      color = materialDatabase->materialParticleColor(material, 0).toRgba();
    else if (auto average = averageTextureColor(materialDatabase->materialPath(material).value(), config))
      color = *average;
    else
      color = hashColor(materialDatabase->materialName(material));
  }
  color[3] = 255;
  m_materials[material] = color;
  return color;
}

Vec4B DebugWorldMapPalette::solid(MaterialId material) {
  if (auto c = m_solids.ptr(material))
    return *c;
  // Lift dark materials so solid ground always reads brighter than the
  // (darkened) background walls of caves.
  Color c = Color::rgba(this->material(material));
  c.setValue(0.5f + 0.5f * c.value());
  Vec4B color = c.toRgba();
  color[3] = 255;
  m_solids[material] = color;
  return color;
}

Vec4B DebugWorldMapPalette::mod(ModId mod) {
  if (auto c = m_mods.ptr(mod))
    return *c;

  auto materialDatabase = Root::singleton().materialDatabase();
  Vec4B color = Vec4B(255, 0, 255, 255);
  if (isRealMod(mod) && materialDatabase->isValidModId(mod)) {
    auto config = materialDatabase->modConfig(mod).value();
    if (auto particleColor = config.opt("particleColor"))
      color = jsonToColor(*particleColor).toRgba();
    else if (auto average = averageTextureColor(materialDatabase->modPath(mod).value(), config))
      color = *average;
    else
      color = hashColor(materialDatabase->modName(mod), 0.9f, 1.0f);
    // Ore textures are mostly rock-coloured specks; push them to stand out.
    Color c = Color::rgba(color);
    c.setSaturation(std::min(1.0f, c.saturation() * 1.6f + 0.2f));
    c.setValue(std::min(1.0f, c.value() * 1.2f + 0.15f));
    color = c.toRgba();
  }
  color[3] = 255;
  m_mods[mod] = color;
  return color;
}

Vec4B DebugWorldMapPalette::liquid(LiquidId liquid) {
  if (auto c = m_liquids.ptr(liquid))
    return *c;

  auto liquidsDatabase = Root::singleton().liquidsDatabase();
  Vec4B color = Vec4B(40, 90, 230, 255);
  if (auto settings = liquidsDatabase->liquidSettings(liquid))
    color = settings->liquidColor;
  color[3] = 255;
  m_liquids[liquid] = color;
  return color;
}

Vec4B DebugWorldMapPalette::cell(DebugWorldMapMode mode, DebugWorldMapCell const& c) {
  bool solid = c.foreground != EmptyMaterialId && c.foreground != NullMaterialId;
  bool wall = c.background != EmptyMaterialId && c.background != NullMaterialId;
  bool ore = solid && c.foregroundMod != NoModId && isRealMod(c.foregroundMod);
  bool wet = !solid && c.liquid != EmptyLiquidId;

  if (mode == DebugWorldMapMode::Terrain) {
    if (solid)
      return ore ? mod(c.foregroundMod) : this->solid(c.foreground);
    Vec4B wallColor = wall ? blend(scale(material(c.background), 0.22f), Vec4B(12, 16, 34, 255), 0.35f) : OpenCell;
    if (wet)
      return blend(wall ? wallColor : (c.terrain ? OpenCaveColor : Vec4B(0, 0, 0, 255)), this->liquid(c.liquid), 0.8f);
    if (wall)
      return wallColor;
    if (c.terrain)
      return OpenCaveColor;
    return OpenCell;
  } else if (mode == DebugWorldMapMode::Material) {
    if (solid)
      return ore ? mod(c.foregroundMod) : material(c.foreground);
    if (wet)
      return blend(wall ? scale(material(c.background), 0.4f) : Vec4B(0, 0, 0, 255), this->liquid(c.liquid), 0.75f);
    if (wall)
      return scale(material(c.background), 0.4f);
    return OpenCell;
  } else if (mode == DebugWorldMapMode::Structure) {
    if (solid)
      return ore ? mod(c.foregroundMod) : StructureSolidColor;
    if (wet)
      return this->liquid(c.liquid);
    if (wall)
      return StructureWallColor;
    return OpenCell;
  } else {
    Vec4B base = c.biomeColor;
    if (solid)
      return base;
    if (wet)
      return blend(scale(base, 0.3f), this->liquid(c.liquid), 0.6f);
    if (wall)
      return scale(base, 0.45f);
    Vec4B open = scale(base, 0.25f);
    open[3] = 110;
    return open;
  }
}

// ---------------------------------------------------------------------------

DebugWorldMapTemplatePool::DebugWorldMapTemplatePool(Json worldParameters, uint64_t seed, size_t maxIdle)
  : m_worldParametersJson(std::move(worldParameters)), m_seed(seed), m_maxIdle(maxIdle) {
  m_parameters = diskLoadVisitableWorldParameters(m_worldParametersJson);
  if (!m_parameters)
    throw StarException("no world parameters");
}

Json const& DebugWorldMapTemplatePool::worldParameters() const {
  return m_worldParametersJson;
}

uint64_t DebugWorldMapTemplatePool::seed() const {
  return m_seed;
}

Vec2U DebugWorldMapTemplatePool::worldSize() const {
  return m_parameters->worldSize;
}

bool DebugWorldMapTemplatePool::matches(Json const& worldParameters, uint64_t seed) const {
  return seed == m_seed && worldParameters == m_worldParametersJson;
}

WorldTemplatePtr DebugWorldMapTemplatePool::acquire() {
  {
    MutexLocker locker(m_mutex);
    if (!m_idle.empty())
      return m_idle.takeLast();
  }
  // Same construction as the world server's instance worlds (UniverseServer
  // builds instance templates from the parameters, default sky and seed).
  return make_shared<WorldTemplate>(m_parameters, SkyParameters(), m_seed);
}

void DebugWorldMapTemplatePool::release(WorldTemplatePtr worldTemplate) {
  if (!worldTemplate)
    return;
  MutexLocker locker(m_mutex);
  if (m_idle.size() < m_maxIdle)
    m_idle.append(std::move(worldTemplate));
}

// ---------------------------------------------------------------------------

namespace {
  // Tile block size work units are aligned to: the sector size of the karst
  // and worm cave selectors (vanilla "sectorSize" 64).
  int const UnitTiles = 64;
  unsigned const MaxImageSize = 4096;

  // Legend keys: kind << 24 | id
  enum LegendKind : uint32_t {
    LegendMaterial = 1,
    LegendOre = 2,
    LegendLiquid = 3,
    LegendBiome = 4,
    LegendMeta = 5,
    LegendSpecial = 6
  };
  enum LegendSpecialId : uint32_t {
    SpecialWall = 1,
    SpecialOpenCave = 2,
    SpecialSolid = 3
  };

  uint32_t legendKey(LegendKind kind, uint32_t id) {
    return ((uint32_t)kind << 24) | (id & 0xffffff);
  }

  int floorDiv(int a, int b) {
    return (a - pmod(a, b)) / b;
  }

  // Groups consecutive pixels whose spans start in the same UnitTiles block.
  List<pair<unsigned, unsigned>> pixelGroups(int origin, unsigned step, unsigned count) {
    List<pair<unsigned, unsigned>> groups;
    unsigned start = 0;
    int block = floorDiv(origin, UnitTiles);
    for (unsigned p = 1; p < count; ++p) {
      int b = floorDiv(origin + (int)(p * step), UnitTiles);
      if (b != block) {
        groups.append({start, p});
        start = p;
        block = b;
      }
    }
    if (count > 0)
      groups.append({start, count});
    return groups;
  }

  // 0 = every 8th group in both axes, 1 = every 4th, 2 = every 2nd, 3 = rest.
  unsigned interleaveLevel(size_t gx, size_t gy) {
    for (unsigned level = 0; level < 3; ++level) {
      size_t m = (size_t)8 >> level;
      if (gx % m == 0 && gy % m == 0)
        return level;
    }
    return 3;
  }

  struct TemplateLease {
    DebugWorldMapTemplatePoolPtr pool;
    WorldTemplatePtr worldTemplate;
    explicit TemplateLease(DebugWorldMapTemplatePoolPtr p) : pool(std::move(p)), worldTemplate(pool->acquire()) {}
    ~TemplateLease() { pool->release(std::move(worldTemplate)); }
    TemplateLease(TemplateLease const&) = delete;
    TemplateLease& operator=(TemplateLease const&) = delete;
  };
}

unsigned DebugWorldMapJob::stepFor(Vec2U regionSize, Settings const& settings) {
  if (settings.step > 0)
    return settings.step;
  unsigned maxWidth = std::max(16u, settings.maxWidth);
  unsigned maxHeight = std::max(16u, settings.maxHeight);
  unsigned step = std::max((regionSize[0] + maxWidth - 1) / maxWidth, (regionSize[1] + maxHeight - 1) / maxHeight);
  return std::max(1u, step);
}

DebugWorldMapJob::DebugWorldMapJob(DebugWorldMapTemplatePoolPtr pool, Settings settings, ImageConstPtr initial)
  : m_pool(std::move(pool)), m_settings(std::move(settings)), m_initial(std::move(initial)),
    m_cancel(false), m_done(false), m_progress(0.0f), m_version(0), m_nextUnit(0), m_pixelsDone(0) {
  m_thread = Thread::invoke("DebugWorldMapJob", [this]() { run(); });
}

DebugWorldMapJob::~DebugWorldMapJob() {
  cancel();
  try {
    m_thread.finish();
  } catch (std::exception const& e) {
    Logger::warn("DebugWorldMapJob: {}", outputException(e, false));
  }
}

void DebugWorldMapJob::cancel() {
  m_cancel = true;
}

bool DebugWorldMapJob::done() const {
  return m_done;
}

float DebugWorldMapJob::progress() const {
  return m_progress;
}

Maybe<String> DebugWorldMapJob::error() const {
  MutexLocker locker(m_resultMutex);
  return m_error;
}

ImageConstPtr DebugWorldMapJob::image() const {
  MutexLocker locker(m_resultMutex);
  return m_result;
}

Json DebugWorldMapJob::info() const {
  MutexLocker locker(m_resultMutex);
  return m_info;
}

uint64_t DebugWorldMapJob::version() const {
  return m_version;
}

ImagePtr DebugWorldMapJob::snapshot(uint64_t* version) const {
  MutexLocker locker(m_imageMutex);
  if (version)
    *version = m_version;
  if (!m_image)
    return {};
  return make_shared<Image>(*m_image);
}

void DebugWorldMapJob::run() {
  int64_t startTime = Time::monotonicMilliseconds();
  try {
    // --- layout -----------------------------------------------------------
    m_worldSize = m_pool->worldSize();
    if (m_worldSize[0] == 0 || m_worldSize[1] == 0)
      throw StarException("world has no size");
    int worldWidth = (int)m_worldSize[0];
    int worldHeight = (int)m_worldSize[1];

    RectI region = RectI(0, 0, worldWidth, worldHeight);
    if (m_settings.region) {
      region = *m_settings.region;
      region.setYMin(clamp(region.yMin(), 0, worldHeight));
      region.setYMax(clamp(region.yMax(), 0, worldHeight));
      if (region.width() > worldWidth)
        region.setXMax(region.xMin() + worldWidth);
      if (region.isEmpty() || region.width() <= 0 || region.height() <= 0)
        throw StarException("empty map region");
    }

    unsigned step = stepFor(Vec2U(region.width(), region.height()), m_settings);
    auto imageSizeFor = [&](unsigned s) {
      return Vec2U((region.width() + s - 1) / s, (region.height() + s - 1) / s);
    };
    while (imageSizeFor(step)[0] > MaxImageSize || imageSizeFor(step)[1] > MaxImageSize)
      ++step;
    m_step = step;
    m_imageSize = imageSizeFor(step);
    m_samples = clamp(m_settings.samples, 1u, 4u);
    m_samples = std::min(m_samples, step);
    // The image covers whole pixels.
    m_region = RectI::withSize(region.min(), Vec2I(m_imageSize[0] * step, m_imageSize[1] * step));

    auto columns = pixelGroups(m_region.xMin(), step, m_imageSize[0]);
    auto rows = pixelGroups(m_region.yMin(), step, m_imageSize[1]);
    List<pair<unsigned, Unit>> ordered;
    for (size_t gy = 0; gy < rows.size(); ++gy) {
      for (size_t gx = 0; gx < columns.size(); ++gx)
        ordered.append({interleaveLevel(gx, gy), Unit{columns[gx].first, rows[gy].first, columns[gx].second, rows[gy].second}});
    }
    std::stable_sort(ordered.begin(), ordered.end(), [](auto const& a, auto const& b) { return a.first < b.first; });
    m_units = ordered.transformed([](pair<unsigned, Unit> const& p) { return p.second; });

    unsigned threads = m_settings.threads;
    if (threads == 0)
      threads = clamp<unsigned>(Thread::numberOfProcessors() > 2 ? Thread::numberOfProcessors() - 2 : 1, 1, 6);
    threads = clamp<unsigned>(threads, 1, 16);
    threads = std::max<unsigned>(1, std::min<unsigned>(threads, m_units.size()));

    {
      MutexLocker locker(m_imageMutex);
      if (m_initial && m_initial->size() == m_imageSize && m_initial->pixelFormat() == PixelFormat::RGBA32)
        m_image = make_shared<Image>(*m_initial);
      else
        m_image = make_shared<Image>(Image::filled(m_imageSize, OpenCell, PixelFormat::RGBA32));
      m_initial.reset();
    }

    JsonObject info{
      {"worldSize", jsonFromVec2U(m_worldSize)},
      {"imageSize", jsonFromVec2U(m_imageSize)},
      {"step", step},
      {"samples", m_samples},
      {"mode", DebugWorldMapModeNames.getRight(m_settings.mode)},
      {"region", jsonFromRectI(m_region)},
      {"threads", threads}};
    {
      MutexLocker locker(m_resultMutex);
      m_info = info;
    }

    // --- render -----------------------------------------------------------
    List<WorkerResult> results;
    results.resize(threads);
    Maybe<String> firstError;
    Mutex errorMutex;
    auto noteError = [&](std::exception const& e) {
      MutexLocker locker(errorMutex);
      if (!firstError)
        firstError = String(strf("{}", outputException(e, false)));
      m_cancel = true;
    };

    List<ThreadFunction<void>> workers;
    for (unsigned i = 1; i < threads; ++i) {
      WorkerResult* result = &results[i];
      workers.append(Thread::invoke("DebugWorldMapWorker", [this, result]() { work(*result); }));
    }
    try {
      work(results[0]);
    } catch (std::exception const& e) {
      noteError(e);
    }
    for (auto& worker : workers) {
      try {
        worker.finish();
      } catch (std::exception const& e) {
        noteError(e);
      }
    }
    workers.clear();

    if (firstError)
      throw StarException(firstError->utf8Ptr());
    if (m_cancel)
      throw StarException("cancelled");

    // --- legend -----------------------------------------------------------
    HashMap<uint32_t, pair<Vec4B, uint64_t>> legend;
    for (auto const& result : results) {
      for (auto const& p : result.legend) {
        auto& entry = legend[p.first];
        entry.first = p.second.first;
        entry.second += p.second.second;
      }
    }
    auto legendList = legend.pairs();
    legendList.sort([](auto const& a, auto const& b) { return a.second.second > b.second.second; });

    auto materialDatabase = Root::singleton().materialDatabase();
    auto liquidsDatabase = Root::singleton().liquidsDatabase();
    TemplateLease lease(m_pool);
    JsonArray legendJson;
    for (auto const& p : legendList.slice(0, 40)) {
      uint32_t kind = p.first >> 24;
      uint32_t id = p.first & 0xffffff;
      String name;
      if (kind == LegendMaterial)
        name = materialDatabase->materialName((MaterialId)id);
      else if (kind == LegendOre)
        name = strf("ore: {}", materialDatabase->modName((ModId)id));
      else if (kind == LegendLiquid)
        name = strf("liquid: {}", liquidsDatabase->liquidName((LiquidId)id));
      else if (kind == LegendBiome) {
        auto biome = lease.worldTemplate->biome((BiomeIndex)id);
        name = biome ? biome->baseName : String("(none)");
      } else if (kind == LegendMeta)
        name = "(meta material)";
      else if (id == SpecialWall)
        name = "cave (background wall)";
      else if (id == SpecialOpenCave)
        name = "open cave (no wall)";
      else if (id == SpecialSolid)
        name = "solid";
      legendJson.append(JsonObject{
        {"name", name},
        {"color", jsonFromColor(Color::rgba(p.second.first))},
        {"samples", p.second.second}});
    }

    ImagePtr finalImage;
    {
      MutexLocker locker(m_imageMutex);
      finalImage = m_image;
    }
    info["legend"] = legendJson;
    info["milliseconds"] = Time::monotonicMilliseconds() - startTime;
    MutexLocker locker(m_resultMutex);
    m_result = finalImage;
    m_info = info;
    m_progress = 1.0f;
    Logger::debug("DebugWorldMapJob: {}x{} px, step {}, {} samples/px, {} threads, {} ms",
        m_imageSize[0], m_imageSize[1], step, m_samples * m_samples, threads, Time::monotonicMilliseconds() - startTime);
  } catch (std::exception const& e) {
    MutexLocker locker(m_resultMutex);
    m_error = String(strf("{}", outputException(e, false)));
  }
  m_done = true;
}

void DebugWorldMapJob::work(WorkerResult& result) {
  TemplateLease lease(m_pool);
  WorldTemplate const& worldTemplate = *lease.worldTemplate;

  DebugWorldMapPalette palette;
  HashMap<BiomeIndex, Vec4B> biomeColors;
  auto biomeColor = [&](BiomeIndex index) -> Vec4B {
    if (auto c = biomeColors.ptr(index))
      return *c;
    String name;
    if (auto biome = worldTemplate.biome(index))
      name = biome->baseName;
    Vec4B color = name.empty() ? Vec4B(128, 128, 128, 255) : DebugWorldMapPalette::hashColor(name);
    biomeColors[index] = color;
    return color;
  };

  DebugWorldMapMode const mode = m_settings.mode;
  unsigned const step = m_step;
  unsigned const n = m_samples;
  int const worldHeight = (int)m_worldSize[1];
  uint64_t const totalPixels = (uint64_t)m_imageSize[0] * m_imageSize[1];

  // Sub-sample offsets inside a pixel span (n = 1: the span centre, as before).
  List<int> offsets;
  for (unsigned i = 0; i < n; ++i)
    offsets.append((int)(((2 * i + 1) * step) / (2 * n)));

  List<Vec4B> buffer;
  while (!m_cancel) {
    size_t unitIndex = m_nextUnit++;
    if (unitIndex >= m_units.size())
      break;
    Unit const unit = m_units[unitIndex];
    unsigned uw = unit.px1 - unit.px0;
    unsigned uh = unit.py1 - unit.py0;
    buffer.resize(uw * uh);

    for (unsigned py = unit.py0; py < unit.py1; ++py) {
      if (m_cancel)
        return;
      int baseY = m_region.yMin() + (int)(py * step);
      for (unsigned px = unit.px0; px < unit.px1; ++px) {
        int baseX = m_region.xMin() + (int)(px * step);
        float sumR = 0, sumG = 0, sumB = 0, sumA = 0;
        Vec4B single;
        for (unsigned sy = 0; sy < n; ++sy) {
          int y = clamp(baseY + offsets[sy], 0, worldHeight - 1);
          for (unsigned sx = 0; sx < n; ++sx) {
            int x = baseX + offsets[sx]; // blockInfo wraps x
            auto block = worldTemplate.blockInfo(x, y);

            DebugWorldMapCell cell;
            cell.foreground = block.foreground;
            cell.foregroundMod = block.foregroundMod;
            cell.background = block.background;
            cell.terrain = block.terrain;
            // Mirrors WorldGenerator's ocean fill (cave liquids are seeded and
            // simulated during generation, so they are not shown).
            if (block.foreground == EmptyMaterialId && block.oceanLiquid != EmptyLiquidId && y < block.oceanLiquidLevel
                && (block.background == EmptyMaterialId || block.encloseLiquids))
              cell.liquid = block.oceanLiquid;
            if (mode == DebugWorldMapMode::Biome)
              cell.biomeColor = biomeColor(block.blockBiomeIndex);

            Vec4B color = palette.cell(mode, cell);
            single = color;
            float a = color[3];
            sumR += color[0] * a;
            sumG += color[1] * a;
            sumB += color[2] * a;
            sumA += a;

            // Legend: what the map shows, by sample count.
            bool solid = block.foreground != EmptyMaterialId && block.foreground != NullMaterialId;
            bool wall = block.background != EmptyMaterialId && block.background != NullMaterialId;
            uint32_t key = 0;
            Vec4B keyColor = color;
            if (mode == DebugWorldMapMode::Biome) {
              key = legendKey(LegendBiome, block.blockBiomeIndex);
              keyColor = cell.biomeColor;
            } else if (solid) {
              if (block.foregroundMod != NoModId && isRealMod(block.foregroundMod))
                key = legendKey(LegendOre, block.foregroundMod);
              else if (mode == DebugWorldMapMode::Structure)
                key = legendKey(LegendSpecial, SpecialSolid);
              else
                key = isRealMaterial(block.foreground) ? legendKey(LegendMaterial, block.foreground) : legendKey(LegendMeta, 0);
            } else if (cell.liquid != EmptyLiquidId) {
              key = legendKey(LegendLiquid, cell.liquid);
            } else if (wall && (mode == DebugWorldMapMode::Terrain || mode == DebugWorldMapMode::Structure)) {
              key = legendKey(LegendSpecial, SpecialWall);
              // Wall colours vary with the material in the terrain mode.
              if (mode == DebugWorldMapMode::Terrain)
                keyColor = DebugWorldMapPalette::blend(Vec4B(40, 40, 40, 255), Vec4B(12, 16, 34, 255), 0.35f);
            } else if (block.terrain && mode == DebugWorldMapMode::Terrain) {
              key = legendKey(LegendSpecial, SpecialOpenCave);
            }
            if (key != 0) {
              auto& entry = result.legend[key];
              entry.first = keyColor;
              entry.second++;
            }
          }
        }

        Vec4B color = single;
        if (n > 1) {
          if (sumA <= 0) {
            color = OpenCell;
          } else {
            color = Vec4B(
              (uint8_t)clamp<float>(sumR / sumA + 0.5f, 0, 255),
              (uint8_t)clamp<float>(sumG / sumA + 0.5f, 0, 255),
              (uint8_t)clamp<float>(sumB / sumA + 0.5f, 0, 255),
              (uint8_t)clamp<float>(sumA / (n * n) + 0.5f, 0, 255));
          }
        }
        if (m_settings.background)
          color = DebugWorldMapPalette::over(*m_settings.background, color);
        buffer[(py - unit.py0) * uw + (px - unit.px0)] = color;
      }
    }

    {
      MutexLocker locker(m_imageMutex);
      for (unsigned py = unit.py0; py < unit.py1; ++py) {
        for (unsigned px = unit.px0; px < unit.px1; ++px)
          m_image->set32(px, py, buffer[(py - unit.py0) * uw + (px - unit.px0)]);
      }
      ++m_version;
    }
    uint64_t done = (m_pixelsDone += (uint64_t)uw * uh);
    m_progress = std::min(0.999f, (float)((double)done / (double)std::max<uint64_t>(1, totalPixels)));
  }
}

pair<ImagePtr, unsigned> renderDebugLiveWorldMap(WorldServer* world, Maybe<RectI> region, unsigned step,
    DebugWorldMapMode mode, DebugWorldMapPalette& palette) {
  step = std::max(1u, step);
  Vec2U worldSize = world->geometry().size();
  int worldWidth = (int)worldSize[0];
  int worldHeight = (int)worldSize[1];
  if (worldWidth <= 0 || worldHeight <= 0)
    return {make_shared<Image>(Image::filled(Vec2U(1, 1), OpenCell, PixelFormat::RGBA32)), 0};

  RectI r = region.value(RectI(0, 0, worldWidth, worldHeight));
  r.setYMin(clamp(r.yMin(), 0, worldHeight));
  r.setYMax(clamp(r.yMax(), 0, worldHeight));
  if (r.width() > worldWidth)
    r.setXMax(r.xMin() + worldWidth);
  Vec2U imageSize(std::max(1, (r.width() + (int)step - 1) / (int)step), std::max(1, (r.height() + (int)step - 1) / (int)step));
  imageSize = imageSize.piecewiseMin(Vec2U::filled(MaxImageSize));
  auto image = make_shared<Image>(Image::filled(imageSize, OpenCell, PixelFormat::RGBA32));
  auto worldTemplate = world->worldTemplate();

  // Sector activity, looked up once per sector.
  int sectorSize = (int)WorldSectorSize;
  int sectorsX = (worldWidth + sectorSize - 1) / sectorSize;
  int sectorsY = (worldHeight + sectorSize - 1) / sectorSize;
  List<int8_t> active(sectorsX * sectorsY, -1);
  unsigned sectors = 0;

  HashMap<BiomeIndex, Vec4B> biomeColors;
  for (unsigned py = 0; py < imageSize[1]; ++py) {
    int y = clamp(r.yMin() + (int)(py * step + step / 2), 0, worldHeight - 1);
    int sy = y / sectorSize;
    for (unsigned px = 0; px < imageSize[0]; ++px) {
      int x = pmod(r.xMin() + (int)(px * step + step / 2), worldWidth);
      int sx = x / sectorSize;
      auto& state = active[sy * sectorsX + sx];
      if (state < 0) {
        state = world->regionActive(RectI::withSize(Vec2I(sx * sectorSize, sy * sectorSize), Vec2I(sectorSize, sectorSize))) ? 1 : 0;
        if (state)
          ++sectors;
      }
      if (!state)
        continue;

      auto const& tile = world->getServerTile(Vec2I(x, y));
      if (tile.foreground == NullMaterialId)
        continue;
      DebugWorldMapCell cell;
      cell.foreground = tile.foreground;
      cell.foregroundMod = tile.foregroundMod;
      cell.background = tile.background;
      cell.liquid = tile.liquid.level > 0.1f ? tile.liquid.liquid : EmptyLiquidId;
      if (mode == DebugWorldMapMode::Biome && worldTemplate) {
        if (auto c = biomeColors.ptr(tile.blockBiomeIndex)) {
          cell.biomeColor = *c;
        } else {
          String name;
          if (auto b = worldTemplate->biome(tile.blockBiomeIndex))
            name = b->baseName;
          cell.biomeColor = name.empty() ? Vec4B(128, 128, 128, 255) : DebugWorldMapPalette::hashColor(name);
          biomeColors[tile.blockBiomeIndex] = cell.biomeColor;
        }
      }
      image->set(px, py, palette.cell(mode, cell));
    }
  }
  return {image, sectors};
}

}
