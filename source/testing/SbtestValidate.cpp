// sbtest_tool validate-assets (tier 2): instantiate and cross-check content.
//
// Every check runs inside Validator::check(), which catches exceptions and
// also captures every engine Error-level log line emitted while it runs, so
// "missing image, using placeholder" style errors count as failures of the
// asset that caused them. Each problem becomes one failure entry with a
// stable `key` (see testing/docs/sim.md, "validate-assets keys").

#include "SbtestCommon.hpp"
#include "StarAssets.hpp"
#include "StarAssetPath.hpp"
#include "StarFile.hpp"
#include "StarJsonExtra.hpp"
#include "StarItemDatabase.hpp"
#include "StarItem.hpp"
#include "StarObjectDatabase.hpp"
#include "StarObject.hpp"
#include "StarMonsterDatabase.hpp"
#include "StarMonster.hpp"
#include "StarNpcDatabase.hpp"
#include "StarNpc.hpp"
#include "StarProjectileDatabase.hpp"
#include "StarProjectile.hpp"
#include "StarStatusEffectDatabase.hpp"
#include "StarTechDatabase.hpp"
#include "StarSpeciesDatabase.hpp"
#include "StarMaterialDatabase.hpp"
#include "StarLiquidsDatabase.hpp"
#include "StarBiomeDatabase.hpp"
#include "StarBiome.hpp"
#include "StarDungeonGenerator.hpp"
#include "StarTreasure.hpp"
#include "StarQuestTemplateDatabase.hpp"
#include "StarCodexDatabase.hpp"
#include "StarCodex.hpp"
#include "StarVehicleDatabase.hpp"
#include "StarVehicle.hpp"
#include "StarStagehandDatabase.hpp"
#include "StarStagehand.hpp"
#include "StarBehaviorDatabase.hpp"
#include "StarSpawnTypeDatabase.hpp"
#include "StarTenantDatabase.hpp"
#include "StarWeatherTypes.hpp"
#include "StarDrawable.hpp"
#include "StarMaterialRenderProfile.hpp"
#include "StarLiquidTypes.hpp"

namespace Star {
namespace Sbtest {

static StringList const AllKinds = {
  "load", "items", "objects", "monsters", "npcs", "projectiles", "statuseffects", "techs", "species",
  "materials", "mods", "liquids", "biomes", "weather", "dungeons", "treasure", "recipes", "quests",
  "codex", "vehicles", "stagehands", "behaviors", "spawntypes", "tenants"
};

// Normalizes an error message into a stable signature: digits collapsed to '#',
// whitespace collapsed, truncated. Keys are `kind|id|signature`.
static String signature(String const& msg) {
  std::string out;
  bool lastDigit = false;
  bool lastSpace = false;
  for (char c : msg.utf8()) {
    if (c >= '0' && c <= '9') {
      if (!lastDigit)
        out.push_back('#');
      lastDigit = true;
      lastSpace = false;
      continue;
    }
    lastDigit = false;
    if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
      if (!lastSpace)
        out.push_back(' ');
      lastSpace = true;
      continue;
    }
    lastSpace = false;
    out.push_back(c);
    if (out.size() >= 200)
      break;
  }
  return String(out).trim();
}

struct Validator {
  AssetsConstPtr assets;
  bool fast = false;
  StringSet kinds;
  CaptureLogSinkPtr sink;
  StringSet knownKeys;
  bool haveBaseline = false;

  JsonArray failures;
  StringSet seenKeys;
  StringSet newKeys;
  StringSet failingKeys;
  OrderedHashMap<String, JsonObject> summary;
  OrderedHashMap<String, double> kindSeconds;
  size_t newFailures = 0;

  bool wants(String const& kind) const {
    return kinds.empty() || kinds.contains(kind);
  }

  // In fast mode, keep a deterministic evenly spaced sample of at most `limit` ids.
  StringList sample(StringList ids, size_t limit) const {
    ids.sort();
    if (!fast || ids.size() <= limit || limit == 0)
      return ids;
    StringList out;
    double step = (double)ids.size() / limit;
    for (size_t i = 0; i < limit; ++i)
      out.append(ids[(size_t)(i * step)]);
    return out;
  }

  void addFailure(String const& kind, String const& id, String const& path, String const& error) {
    String sig = signature(error);
    String dedupe = strf("{}|{}|{}", kind, id, sig);
    if (seenKeys.contains(dedupe))
      return;
    seenKeys.add(dedupe);
    // Identity used by baselines and the runner (testing/sbtest_py/assetsdiff.py): "kind:id".
    String key = strf("{}:{}", kind, id);
    bool known = knownKeys.contains(key);
    if (!known && !newKeys.contains(key)) {
      newKeys.add(key);
      ++newFailures;
    }
    failingKeys.add(key);
    JsonObject f{
      {"kind", kind},
      {"id", id},
      {"name", id},
      {"path", path},
      {"error", error},
      {"signature", sig},
      {"key", key}
    };
    if (haveBaseline)
      f["known"] = known;
    failures.append(std::move(f));
  }

  void count(String const& kind, bool failed) {
    auto& s = summary[kind];
    s["checked"] = s.value("checked", 0).toUInt() + 1;
    s["failed"] = s.value("failed", 0).toUInt() + (failed ? 1 : 0);
  }

  // Runs `fn`, collecting thrown exceptions, explicit problems and engine errors.
  void check(String const& kind, String const& id, String const& path, function<void(StringList&)> fn) {
    StringList problems;
    sink->beginCapture();
    try {
      fn(problems);
    } catch (std::exception const& e) {
      problems.append(oneLine(String(printException(e, false))));
    } catch (...) {
      problems.append("unknown exception");
    }
    for (auto line : sink->endCapture()) {
      // drop the C++ backtrace, keep the message
      if (auto i = line.find(" | Stack trace"); i != NPos)
        line = line.substr(0, i);
      problems.append("engine error: " + line);
    }
    count(kind, !problems.empty());
    for (auto const& p : problems)
      addFailure(kind, id, path, p);
  }

  // Image reference check without decoding: base file exists and the frame
  // (sub path) exists in its .frames specification.
  void checkImage(String const& image, String const& what, StringList& problems) {
    if (image.empty())
      return;
    AssetPath p = AssetPath::split(image);
    if (p.basePath.empty() || AssetPath::isEmbedded(p.basePath))
      return;
    if (p.basePath.contains("<")) // unresolved tag, cannot check statically
      return;
    if (!assets->assetExists(p.basePath)) {
      problems.append(strf("{} image '{}' does not exist", what, p.basePath));
      return;
    }
    if (p.subPath && !p.subPath->contains("<")) {
      auto frames = assets->imageFrames(p.basePath);
      if (!frames) {
        problems.append(strf("{} image '{}' has frame '{}' but no .frames file", what, p.basePath, *p.subPath));
      } else if (!frames->getRect(*p.subPath)) {
        problems.append(strf("{} image '{}' has no frame '{}' ({})", what, p.basePath, *p.subPath, frames->framesFile));
      }
    }
  }

  void checkDrawables(List<Drawable> const& drawables, String const& what, StringList& problems) {
    for (auto const& d : drawables) {
      if (d.isImage()) {
        AssetPath image = d.imagePart().image;
        image.directives.clear();
        checkImage(AssetPath::join(image), what, problems);
      }
    }
  }

  void checkScripts(StringList const& scripts, String const& baseDir, String const& what, StringList& problems) {
    for (auto const& s : scripts) {
      String path = AssetPath::relativeTo(baseDir, s);
      if (!assets->assetExists(path))
        problems.append(strf("{} script '{}' does not exist", what, path));
    }
  }

  void checkAssetExists(String const& path, String const& what, StringList& problems) {
    if (!path.empty() && !assets->assetExists(AssetPath::split(path).basePath))
      problems.append(strf("{} '{}' does not exist", what, path));
  }

  // Scans files of an extension and reads the name field of each.
  List<pair<String, String>> scanNamed(String const& extension, function<Maybe<String>(Json const&)> nameOf, String const& kind) {
    List<pair<String, String>> out;
    for (auto const& file : assets->scanExtension(extension)) {
      try {
        auto json = assets->json(file);
        if (auto n = nameOf(json))
          out.append({*n, file});
      } catch (std::exception const& e) {
        count(kind, true);
        addFailure(kind, file, file, oneLine(String(printException(e, false))));
      }
    }
    out.sort([](auto const& a, auto const& b) { return a.first < b.first; });
    return out;
  }

  List<pair<String, String>> sampleNamed(List<pair<String, String>> named, size_t limit) const {
    if (!fast || named.size() <= limit)
      return named;
    List<pair<String, String>> out;
    double step = (double)named.size() / limit;
    for (size_t i = 0; i < limit; ++i)
      out.append(named[(size_t)(i * step)]);
    return out;
  }
};

int runValidateAssets(ToolArgs const& args) {
  double t0 = wallClock();
  RootUPtr root;
  Validator v;
  v.sink = captureSink();
  try {
    root = makeRoot(args);
  } catch (std::exception const& e) {
    coutf("validate-assets: setup error: {}\n", outputException(e, false));
    return ExitSetup;
  }
  double rootSeconds = wallClock() - t0;

  v.assets = root->assets();
  v.fast = args.has("fast");
  for (auto const& k : args.optAll("kinds")) {
    for (auto const& part : k.split(','))
      if (!part.trim().empty())
        v.kinds.add(part.trim());
  }
  for (auto const& k : v.kinds) {
    if (!AllKinds.contains(k)) {
      coutf("validate-assets: unknown kind '{}'. Known: {}\n", k, AllKinds.join(","));
      return ExitSetup;
    }
  }

  String profile = args.opt("profile").value("vanilla");
  if (auto baselinePath = args.opt("baseline")) {
    try {
      auto baseline = Json::parseJson(File::readFileString(*baselinePath));
      // Accepts {"<profile>": [ "kind:id" | {"kind","name"|"id"} ... ]} (assetsdiff.py format).
      for (auto const& k : baseline.get(profile, JsonArray()).iterateArray()) {
        if (k.isType(Json::Type::String))
          v.knownKeys.add(k.toString());
        else
          v.knownKeys.add(strf("{}:{}", k.getString("kind", ""), k.optString("name").orMaybe(k.optString("id")).value("")));
      }
      v.haveBaseline = true;
    } catch (std::exception const& e) {
      coutf("validate-assets: cannot read baseline '{}': {}\n", *baselinePath, outputException(e, false));
      return ExitSetup;
    }
  }

  // Engine errors emitted while Root and the asset sources were loaded.
  for (auto const& line : v.sink->firstErrors()) {
    v.count("load", true);
    v.addFailure("load", "root", "", "engine error: " + line);
  }

  auto& assets = v.assets;
  uint64_t const seed = 1234;

  // Databases are constructed lazily; construct each inside a check so that
  // loading errors are attributed to the database.
  auto timed = [&](String const& kind, function<void()> fn) {
    if (!v.wants(kind))
      return;
    double s = wallClock();
    fn();
    v.kindSeconds[kind] = wallClock() - s;
    coutf("validate-assets: {:<14} {:6.2f}s\n", kind, v.kindSeconds[kind]);
  };

  ItemDatabaseConstPtr itemDb;
  v.check("load", "itemDatabase", "", [&](StringList&) { itemDb = root->itemDatabase(); });
  MonsterDatabaseConstPtr monsterDb;
  v.check("load", "monsterDatabase", "", [&](StringList&) { monsterDb = root->monsterDatabase(); });
  NpcDatabaseConstPtr npcDb;
  v.check("load", "npcDatabase", "", [&](StringList&) { npcDb = root->npcDatabase(); });
  ProjectileDatabaseConstPtr projectileDb;
  v.check("load", "projectileDatabase", "", [&](StringList&) { projectileDb = root->projectileDatabase(); });
  StatusEffectDatabaseConstPtr statusDb;
  v.check("load", "statusEffectDatabase", "", [&](StringList&) { statusDb = root->statusEffectDatabase(); });
  TreasureDatabaseConstPtr treasureDb;
  v.check("load", "treasureDatabase", "", [&](StringList&) { treasureDb = root->treasureDatabase(); });
  SpeciesDatabaseConstPtr speciesDb;
  v.check("load", "speciesDatabase", "", [&](StringList&) { speciesDb = root->speciesDatabase(); });
  ObjectDatabaseConstPtr objectDb;
  v.check("load", "objectDatabase", "", [&](StringList&) { objectDb = root->objectDatabase(); });
  BiomeDatabaseConstPtr biomeDb;
  v.check("load", "biomeDatabase", "", [&](StringList&) { biomeDb = root->biomeDatabase(); });
  for (auto const& p : StringList{"materialDatabase", "liquidsDatabase", "techDatabase", "dungeonDefinitions",
           "questTemplateDatabase", "codexDatabase", "vehicleDatabase", "stagehandDatabase", "behaviorDatabase",
           "spawnTypeDatabase", "tenantDatabase", "plantDatabase", "particleDatabase", "damageDatabase",
           "danceDatabase", "radioMessageDatabase", "collectionDatabase", "aiDatabase", "terrainDatabase",
           "tilesetDatabase", "statisticsDatabase", "effectSourceDatabase", "functionDatabase", "emoteProcessor",
           "nameGenerator", "versioningDatabase", "playerFactory"}) {
    v.check("load", p, "", [&](StringList&) {
      if (p == "materialDatabase") root->materialDatabase();
      else if (p == "liquidsDatabase") root->liquidsDatabase();
      else if (p == "techDatabase") root->techDatabase();
      else if (p == "dungeonDefinitions") root->dungeonDefinitions();
      else if (p == "questTemplateDatabase") root->questTemplateDatabase();
      else if (p == "codexDatabase") root->codexDatabase();
      else if (p == "vehicleDatabase") root->vehicleDatabase();
      else if (p == "stagehandDatabase") root->stagehandDatabase();
      else if (p == "behaviorDatabase") root->behaviorDatabase();
      else if (p == "spawnTypeDatabase") root->spawnTypeDatabase();
      else if (p == "tenantDatabase") root->tenantDatabase();
      else if (p == "plantDatabase") root->plantDatabase();
      else if (p == "particleDatabase") root->particleDatabase();
      else if (p == "damageDatabase") root->damageDatabase();
      else if (p == "danceDatabase") root->danceDatabase();
      else if (p == "radioMessageDatabase") root->radioMessageDatabase();
      else if (p == "collectionDatabase") root->collectionDatabase();
      else if (p == "aiDatabase") root->aiDatabase();
      else if (p == "terrainDatabase") root->terrainDatabase();
      else if (p == "tilesetDatabase") root->tilesetDatabase();
      else if (p == "statisticsDatabase") root->statisticsDatabase();
      else if (p == "effectSourceDatabase") root->effectSourceDatabase();
      else if (p == "functionDatabase") root->functionDatabase();
      else if (p == "emoteProcessor") root->emoteProcessor();
      else if (p == "nameGenerator") root->nameGenerator();
      else if (p == "versioningDatabase") root->versioningDatabase();
      else if (p == "playerFactory") root->playerFactory();
    });
  }
  double loadSeconds = wallClock() - t0;

  if (!itemDb || !monsterDb || !npcDb || !projectileDb || !statusDb || !treasureDb || !speciesDb || !objectDb || !biomeDb) {
    coutf("validate-assets: a core database failed to load, see failures\n");
  }

  StringSet itemNames;
  if (itemDb)
    itemNames = StringSet::from(itemDb->allItems());
  StringSet monsterTypes;
  if (monsterDb)
    monsterTypes = StringSet::from(monsterDb->monsterTypes());
  StringSet treasurePools;
  if (treasureDb)
    treasurePools = StringSet::from(treasureDb->treasurePools());
  StringSet speciesNames;
  if (speciesDb)
    speciesNames = StringSet::from(speciesDb->allSpecies().keys());

  StringList playableSpecies;
  try {
    for (auto const& s : assets->json("/interface/windowconfig/charcreation.config:speciesOrdering").iterateArray())
      if (speciesNames.contains(s.toString()))
        playableSpecies.append(s.toString());
  } catch (...) {}
  if (playableSpecies.empty())
    playableSpecies = speciesNames.values();

  auto checkItemDescriptor = [&](ItemDescriptor const& d, String const& what, StringList& problems) {
    if (d.isNull())
      return;
    if (!itemNames.contains(d.name()))
      problems.append(strf("{} references unknown item '{}'", what, d.name()));
  };

  // ---- items ---------------------------------------------------------------
  timed("items", [&]() {
    if (!itemDb) return;
    for (auto const& name : v.sample(itemDb->allItems(), 1500)) {
      String path = itemDb->itemFile(name).value("");
      v.check("items", name, path, [&](StringList& problems) {
        auto item = itemDb->item(ItemDescriptor(name, 1), {}, seed);
        if (!item) {
          problems.append("ItemDatabase::item returned null");
          return;
        }
        v.checkDrawables(item->iconDrawables(), "inventory icon", problems);
        if (!item->largeImage().empty())
          v.checkImage(item->largeImage(), "largeImage", problems);
        if (auto obj = item->instanceValue("objectName"); obj.isType(Json::Type::String) && objectDb) {
          if (!objectDb->isObject(obj.toString()))
            problems.append(strf("objectName '{}' is not an object", obj.toString()));
        }
      });
    }
  });

  // ---- objects -------------------------------------------------------------
  timed("objects", [&]() {
    if (!objectDb) return;
    for (auto const& name : v.sample(objectDb->allObjects(), 800)) {
      String path;
      try { path = objectDb->getConfig(name)->path; } catch (...) {}
      v.check("objects", name, path, [&](StringList& problems) {
        auto config = objectDb->getConfig(name);
        auto const& orientations = objectDb->getOrientations(name);
        if (orientations.empty())
          problems.append("object has no orientations");
        auto object = objectDb->createObject(name);
        // Same tag resolution as Object::orientationDrawables (color + imageKeys, unknown -> "default").
        StringMap<String> imageKeys;
        imageKeys["color"] = config->config.getString("color", "default");
        for (auto const& p : config->config.getObject("imageKeys", {}))
          imageKeys[p.first] = p.second.toString();
        for (size_t i = 0; i < orientations.size(); ++i) {
          for (auto const& layer : orientations[i]->imageLayers) {
            if (!layer.isImage())
              continue;
            AssetPath image = layer.imagePart().image;
            image.directives.clear();
            v.checkImage(AssetPath::join(image).replaceTags(imageKeys, true, "default"), strf("orientation {}", i), problems);
          }
        }
      });
    }
  });

  // ---- monsters ------------------------------------------------------------
  timed("monsters", [&]() {
    if (!monsterDb) return;
    for (auto const& type : v.sample(monsterTypes.values(), 400)) {
      v.check("monsters", type, "", [&](StringList& problems) {
        auto variant = monsterDb->monsterVariant(type, seed);
        v.checkScripts(variant.scripts, "/", "monster", problems);
        auto pools = variant.dropPoolConfig;
        auto checkPool = [&](Json const& p) {
          if (p.isType(Json::Type::String) && !treasurePools.contains(p.toString()))
            problems.append(strf("dropPool references unknown treasure pool '{}'", p.toString()));
        };
        if (pools.isType(Json::Type::Array)) {
          for (auto const& e : pools.iterateArray()) {
            if (e.isType(Json::Type::Object))
              for (auto const& p : e.iterateObject())
                checkPool(p.second);
            else
              checkPool(e);
          }
        } else if (pools.isType(Json::Type::Object)) {
          for (auto const& p : pools.iterateObject())
            checkPool(p.second);
        } else {
          checkPool(pools);
        }
        auto monster = monsterDb->createMonster(variant, 1.0f);
        if (!monster)
          problems.append("createMonster returned null");
      });
    }
  });

  // ---- npcs ----------------------------------------------------------------
  timed("npcs", [&]() {
    if (!npcDb) return;
    auto named = v.scanNamed("npctype", [](Json const& j) { return j.optString("type"); }, "npcs");
    named = v.sampleNamed(named, 250);
    size_t index = 0;
    for (auto const& p : named) {
      StringList speciesList = playableSpecies;
      if (v.fast && !speciesList.empty())
        speciesList = {playableSpecies[index++ % playableSpecies.size()]};
      for (auto const& species : speciesList) {
        v.check("npcs", strf("{}/{}", p.first, species), p.second, [&](StringList& problems) {
          auto variant = npcDb->generateNpcVariant(species, p.first, 1.0f, seed, Json());
          v.checkScripts(variant.scripts, "/", "npc", problems);
          for (auto const& item : variant.items)
            checkItemDescriptor(item.second, strf("item slot '{}'", item.first), problems);
          for (auto const& pool : variant.dropPools)
            if (!treasurePools.contains(pool))
              problems.append(strf("dropPool references unknown treasure pool '{}'", pool));
          auto npc = npcDb->createNpc(variant);
          if (!npc)
            problems.append("createNpc returned null");
        });
      }
    }
  });

  // ---- projectiles ---------------------------------------------------------
  timed("projectiles", [&]() {
    if (!projectileDb) return;
    StringMap<String> projectileFiles;
    for (auto const& file : assets->scanExtension("projectile")) {
      try {
        projectileFiles[assets->json(file).getString("projectileName")] = file;
      } catch (...) {}
    }
    for (auto const& type : v.sample(projectileDb->allProjectileTypes(), 600)) {
      String file = projectileFiles.value(type);
      v.check("projectiles", type, file, [&](StringList& problems) {
        auto config = projectileDb->projectileConfig(type);
        auto projectile = projectileDb->createProjectile(type);
        if (!projectile)
          problems.append("createProjectile returned null");
        if (auto image = config.optString("image"); image && !file.empty())
          v.checkAssetExists(AssetPath::relativeTo(AssetPath::directory(file), AssetPath::split(image->replaceTags(StringMap<String>(), true, "0")).basePath), "image", problems);
      });
    }
  });

  // ---- status effects ------------------------------------------------------
  timed("statuseffects", [&]() {
    if (!statusDb) return;
    auto named = v.scanNamed("statuseffect", [](Json const& j) { return j.optString("name"); }, "statuseffects");
    for (auto const& p : v.sampleNamed(named, 400)) {
      v.check("statuseffects", p.first, p.second, [&](StringList& problems) {
        if (!statusDb->isUniqueEffect(p.first)) {
          problems.append("not registered as a unique status effect");
          return;
        }
        auto config = statusDb->uniqueEffectConfig(p.first);
        v.checkScripts(config.scripts, "/", "status effect", problems);
        if (config.animationConfig)
          v.checkAssetExists(*config.animationConfig, "animationConfig", problems);
        if (config.icon)
          v.checkImage(*config.icon, "icon", problems);
      });
    }
  });

  // ---- techs ---------------------------------------------------------------
  timed("techs", [&]() {
    auto techDb = root->techDatabase();
    auto named = v.scanNamed("tech", [](Json const& j) { return j.optString("name"); }, "techs");
    for (auto const& p : v.sampleNamed(named, 200)) {
      v.check("techs", p.first, p.second, [&](StringList& problems) {
        if (!techDb->contains(p.first)) {
          problems.append("tech not registered");
          return;
        }
        auto tech = techDb->tech(p.first);
        v.checkScripts(tech.scripts, "/", "tech", problems);
        if (tech.animationConfig)
          v.checkAssetExists(*tech.animationConfig, "animationConfig", problems);
        v.checkImage(tech.icon, "icon", problems);
      });
    }
  });

  // ---- species -------------------------------------------------------------
  timed("species", [&]() {
    if (!speciesDb) return;
    for (auto const& name : speciesNames.values()) {
      v.check("species", name, "", [&](StringList& problems) {
        auto def = speciesDb->species(name);
        for (auto gender : {Gender::Male, Gender::Female}) {
          auto result = speciesDb->generateHumanoid(name, (int64_t)seed, gender);
          speciesDb->humanoidConfig(result.identity);
        }
      });
    }
  });

  // ---- materials / mods / liquids -----------------------------------------
  timed("materials", [&]() {
    auto materialDb = root->materialDatabase();
    for (auto const& name : v.sample(materialDb->materialNames(), 400)) {
      v.check("materials", name, "", [&](StringList& problems) {
        auto id = materialDb->materialId(name);
        if (materialDb->isMetaMaterialName(name))
          return;
        auto profile = materialDb->materialRenderProfile(id);
        auto config = materialDb->materialConfig(id);
        if (!profile && config && config->contains("renderTemplate"))
          problems.append("has renderTemplate but no render profile");
        if (config) {
          if (auto drop = config->optString("itemDrop"))
            if (!itemNames.contains(*drop))
              problems.append(strf("itemDrop references unknown item '{}'", *drop));
        }
      });
    }
  });
  timed("mods", [&]() {
    auto materialDb = root->materialDatabase();
    for (auto const& name : v.sample(materialDb->modNames(), 200)) {
      v.check("mods", name, "", [&](StringList& problems) {
        auto id = materialDb->modId(name);
        materialDb->modRenderProfile(id);
        if (auto config = materialDb->modConfig(id)) {
          if (auto drop = config->optString("itemDrop"))
            if (!itemNames.contains(*drop))
              problems.append(strf("itemDrop references unknown item '{}'", *drop));
        }
      });
    }
  });
  timed("liquids", [&]() {
    auto liquidsDb = root->liquidsDatabase();
    for (auto const& name : v.sample(liquidsDb->liquidNames(), 200)) {
      v.check("liquids", name, "", [&](StringList& problems) {
        auto id = liquidsDb->liquidId(name);
        if (id == EmptyLiquidId)
          return;
        auto settings = liquidsDb->liquidSettings(id);
        if (!settings)
          problems.append("no liquid settings");
        if (auto config = liquidsDb->liquidConfig(id)) {
          if (auto drop = config->optString("itemDrop"))
            if (!itemNames.contains(*drop))
              problems.append(strf("itemDrop references unknown item '{}'", *drop));
          for (auto const& e : config->getArray("statusEffects", {}))
            if (e.isType(Json::Type::String) && statusDb && !statusDb->isUniqueEffect(e.toString()))
              problems.append(strf("statusEffects references unknown effect '{}'", e.toString()));
        }
      });
    }
  });

  // ---- biomes / weather ----------------------------------------------------
  StringSet weatherNames;
  if (biomeDb)
    weatherNames = StringSet::from(biomeDb->weatherNames());
  timed("biomes", [&]() {
    if (!biomeDb) return;
    for (auto const& name : v.sample(biomeDb->biomeNames(), 80)) {
      v.check("biomes", name, "", [&](StringList& problems) {
        auto biome = biomeDb->createBiome(name, seed, 500.0f, 1.0f);
        if (!biome)
          problems.append("createBiome returned null");
        for (auto const& e : biomeDb->biomeStatusEffects(name))
          if (statusDb && !statusDb->isUniqueEffect(e))
            problems.append(strf("statusEffects references unknown effect '{}'", e));
        if (biomeDb->biomeHasWeather(name)) {
          auto pool = biomeDb->biomeWeathers(name, seed, 1.0f);
          for (auto const& w : pool.items())
            if (!weatherNames.contains(w.second))
              problems.append(strf("weather pool references unknown weather '{}'", w.second));
        }
      });
    }
  });
  timed("weather", [&]() {
    if (!biomeDb) return;
    for (auto const& name : weatherNames.values()) {
      v.check("weather", name, "", [&](StringList& problems) {
        auto type = biomeDb->weatherType(name);
        for (auto const& p : type.projectiles)
          if (projectileDb && !projectileDb->isProjectile(p.projectile))
            problems.append(strf("weather projectile '{}' does not exist", p.projectile));
        for (auto const& e : type.statusEffects)
          if (statusDb && !statusDb->isUniqueEffect(e))
            problems.append(strf("weather status effect '{}' does not exist", e));
      });
    }
  });

  // ---- dungeons ------------------------------------------------------------
  timed("dungeons", [&]() {
    auto dungeons = root->dungeonDefinitions();
    auto named = v.scanNamed("dungeon", [](Json const& j) { return j.get("metadata", JsonObject()).optString("name"); }, "dungeons");
    for (auto const& p : v.sampleNamed(named, 80)) {
      v.check("dungeons", p.first, p.second, [&](StringList& problems) {
        auto def = dungeons->get(p.first);
        if (!def)
          problems.append("DungeonDefinitions::get returned null");
      });
    }
  });

  // ---- treasure ------------------------------------------------------------
  timed("treasure", [&]() {
    if (!treasureDb) return;
    List<uint64_t> seeds = v.fast ? List<uint64_t>{1} : List<uint64_t>{1, 2, 3};
    for (auto const& pool : v.sample(treasurePools.values(), 600)) {
      v.check("treasure", pool, "", [&](StringList& problems) {
        for (auto s : seeds) {
          for (auto const& item : treasureDb->createTreasure(pool, 1.0f, s)) {
            if (!item)
              problems.append("treasure produced a null item");
            else if (!itemNames.contains(item->name()))
              problems.append(strf("treasure produced unknown item '{}'", item->name()));
          }
        }
      });
    }
  });

  // ---- recipes -------------------------------------------------------------
  timed("recipes", [&]() {
    if (!itemDb) return;
    StringSet currencies;
    try {
      currencies = StringSet::from(assets->json("/currencies.config").toObject().keys());
    } catch (...) {}
    List<ItemRecipe> recipes = itemDb->allRecipes().values();
    recipes.sort([](ItemRecipe const& a, ItemRecipe const& b) { return a.output.name() < b.output.name(); });
    size_t i = 0;
    size_t stride = v.fast && recipes.size() > 1500 ? recipes.size() / 1500 : 1;
    for (auto const& recipe : recipes) {
      if (i++ % stride != 0)
        continue;
      v.check("recipes", recipe.output.name(), "", [&](StringList& problems) {
        checkItemDescriptor(recipe.output, "recipe output", problems);
        for (auto const& input : recipe.inputs)
          checkItemDescriptor(input, "recipe input", problems);
        for (auto const& c : recipe.currencyInputs)
          if (!currencies.empty() && !currencies.contains(c.first))
            problems.append(strf("recipe currency '{}' does not exist", c.first));
      });
    }
  });

  // ---- quests --------------------------------------------------------------
  timed("quests", [&]() {
    auto questDb = root->questTemplateDatabase();
    for (auto const& id : v.sample(questDb->allQuestTemplateIds(), 300)) {
      v.check("quests", id, "", [&](StringList& problems) {
        auto quest = questDb->questTemplate(id);
        if (!quest) {
          problems.append("questTemplate returned null");
          return;
        }
        if (quest->script)
          v.checkAssetExists(*quest->script, "script", problems);
        for (auto const& rewardSet : quest->rewards)
          for (auto const& r : rewardSet)
            checkItemDescriptor(r, "reward", problems);
        for (auto const& r : quest->requiredItems)
          checkItemDescriptor(r, "requiredItem", problems);
      });
    }
  });

  // ---- codex ---------------------------------------------------------------
  timed("codex", [&]() {
    auto codexDb = root->codexDatabase();
    auto codexes = codexDb->codexes();
    for (auto const& id : v.sample(codexes.keys(), 200)) {
      v.check("codex", id, "", [&](StringList& problems) {
        auto codex = codexes.get(id);
        if (!codex->icon().empty())
          v.checkImage(AssetPath::relativeTo(codex->directory(), codex->icon()), "icon", problems);
        if (codex->pageCount() == 0)
          problems.append("codex has no pages");
        if (itemDb && !itemNames.contains(id + "-codex"))
          problems.append(strf("no codex item '{}-codex'", id));
      });
    }
  });

  // ---- vehicles / stagehands / behaviors -----------------------------------
  timed("vehicles", [&]() {
    auto vehicleDb = root->vehicleDatabase();
    auto named = v.scanNamed("vehicle", [](Json const& j) { return j.optString("name"); }, "vehicles");
    for (auto const& p : named) {
      v.check("vehicles", p.first, p.second, [&](StringList& problems) {
        if (!vehicleDb->create(p.first))
          problems.append("VehicleDatabase::create returned null");
      });
    }
  });
  timed("stagehands", [&]() {
    auto stagehandDb = root->stagehandDatabase();
    auto named = v.scanNamed("stagehand", [](Json const& j) { return j.optString("type"); }, "stagehands");
    for (auto const& p : named) {
      v.check("stagehands", p.first, p.second, [&](StringList& problems) {
        if (!stagehandDb->createStagehand(p.first))
          problems.append("createStagehand returned null");
        auto config = v.assets->json(p.second);
        if (auto scripts = config.opt("scripts"))
          v.checkScripts(jsonToStringList(*scripts), AssetPath::directory(p.second), "stagehand", problems);
      });
    }
  });
  timed("behaviors", [&]() {
    auto behaviorDb = root->behaviorDatabase();
    auto named = v.scanNamed("behavior", [](Json const& j) { return j.optString("name"); }, "behaviors");
    for (auto const& p : v.sampleNamed(named, 300)) {
      v.check("behaviors", p.first, p.second, [&](StringList& problems) {
        if (!behaviorDb->behaviorTree(p.first))
          problems.append("behaviorTree returned null");
      });
    }
  });

  // ---- spawn types ---------------------------------------------------------
  timed("spawntypes", [&]() {
    auto spawnDb = root->spawnTypeDatabase();
    List<pair<String, String>> named;
    for (auto const& file : assets->scanExtension("spawntypes")) {
      try {
        for (auto const& e : assets->json(file).iterateArray())
          if (auto n = e.optString("name"))
            named.append({*n, file});
      } catch (std::exception const& e) {
        v.count("spawntypes", true);
        v.addFailure("spawntypes", file, file, oneLine(String(printException(e, false))));
      }
    }
    named.sort([](auto const& a, auto const& b) { return a.first < b.first; });
    for (auto const& p : v.sampleNamed(named, 300)) {
      v.check("spawntypes", p.first, p.second, [&](StringList& problems) {
        auto st = spawnDb->spawnType(p.first);
        auto checkMonster = [&](String const& m) {
          if (!monsterTypes.contains(m))
            problems.append(strf("monsterType '{}' does not exist", m));
        };
        if (auto s = st.monsterType.ptr<String>())
          checkMonster(*s);
        else
          for (auto const& w : st.monsterType.get<WeightedPool<String>>().items())
            checkMonster(w.second);
      });
    }
  });

  // ---- tenants -------------------------------------------------------------
  timed("tenants", [&]() {
    auto tenantDb = root->tenantDatabase();
    auto named = v.scanNamed("tenant", [](Json const& j) { return j.optString("name"); }, "tenants");
    for (auto const& p : v.sampleNamed(named, 300)) {
      v.check("tenants", p.first, p.second, [&](StringList& problems) {
        auto tenant = tenantDb->getTenant(p.first);
        if (!tenant) {
          problems.append("getTenant returned null");
          return;
        }
        for (auto const& spawnable : tenant->tenants) {
          if (auto npc = spawnable.ptr<TenantNpcSpawnable>()) {
            for (auto const& s : npc->species)
              if (!speciesNames.contains(s))
                problems.append(strf("npc species '{}' does not exist", s));
            try {
              npcDb->buildConfig(npc->type);
            } catch (std::exception const& e) {
              problems.append(strf("npc type '{}' invalid: {}", npc->type, oneLine(String(printException(e, false)), 300)));
            }
          } else if (auto monster = spawnable.ptr<TenantMonsterSpawnable>()) {
            if (!monsterTypes.contains(monster->type))
              problems.append(strf("monster type '{}' does not exist", monster->type));
          }
        }
      });
    }
  });

  // ---- report ----------------------------------------------------------------
  double total = wallClock() - t0;
  JsonObject summary;
  size_t totalChecked = 0;
  for (auto const& p : v.summary) {
    JsonObject s = p.second;
    s["seconds"] = v.kindSeconds.value(p.first, 0.0);
    totalChecked += s.value("checked", 0).toUInt();
    summary[p.first] = s;
  }

  JsonObject report{
    {"tool", "validate-assets"},
    {"fast", v.fast},
    {"profile", profile},
    {"kinds", v.kinds.empty() ? JsonArray(AllKinds.begin(), AllKinds.end()) : jsonFromStringSet(v.kinds)},
    {"summary", summary},
    {"checked", totalChecked},
    {"failed", v.failures.size()},
    {"failures", v.failures},
    {"rootLoadSeconds", rootSeconds},
    {"databaseLoadSeconds", loadSeconds - rootSeconds},
    {"wallSeconds", total},
    {"engineLog", JsonObject{{"errors", v.sink->errors()}, {"warnings", v.sink->warnings()}}},
    {"keyFormat", "key = kind:id (baseline identity); signature = error text with digit runs -> #, whitespace collapsed, max 200 chars"}
  };
  if (v.haveBaseline) {
    report["baselineKnown"] = v.knownKeys.size();
    report["newFailures"] = v.newFailures;
    JsonArray fixed;
    for (auto const& k : v.knownKeys.values()) {
      auto kind = k.split(':', 1).at(0);
      if (!v.failingKeys.contains(k) && v.wants(kind) && !v.fast)
        fixed.append(k);
    }
    report["fixedKnown"] = fixed;
  }

  if (auto out = args.opt("json"))
    writeJsonFile(report, *out);

  coutf("validate-assets: checked {} entries, {} failures{} in {:.2f}s (root {:.2f}s)\n", totalChecked, v.failures.size(),
      v.haveBaseline ? strf(" ({} new)", v.newFailures) : String(), total, rootSeconds);

  // When a baseline is given, only new failures fail the run.
  size_t failing = v.haveBaseline ? v.newFailures : v.failures.size();
  return failing ? ExitFail : ExitPass;
}

}
}
