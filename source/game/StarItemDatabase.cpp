#include "StarItemDatabase.hpp"
#include "StarCodexDatabase.hpp"
#include "StarJsonExtra.hpp"
#include "StarRoot.hpp"
#include "StarAssets.hpp"
#include "StarCasting.hpp"
#include "StarCurrency.hpp"
#include "StarConsumableItem.hpp"
#include "StarBlueprintItem.hpp"
#include "StarCodexItem.hpp"
#include "StarLiquidItem.hpp"
#include "StarMaterialItem.hpp"
#include "StarObjectItem.hpp"
#include "StarItemDrop.hpp"
#include "StarInspectionTool.hpp"
#include "StarInstrumentItem.hpp"
#include "StarThrownItem.hpp"
#include "StarUnlockItem.hpp"
#include "StarActiveItem.hpp"
#include "StarAugmentItem.hpp"
#include "StarTools.hpp"
#include "StarArmors.hpp"
#include "StarObjectDatabase.hpp"
#include "StarRootLuaBindings.hpp"
#include "StarItemLuaBindings.hpp"
#include "StarConfigLuaBindings.hpp"
#include "StarUtilityLuaBindings.hpp"
#include "StarLuaRoot.hpp"
#include "StarRebuilder.hpp"

namespace Star {

EnumMap<ItemType> ItemTypeNames{
  {ItemType::Generic, "generic"},
  {ItemType::LiquidItem, "liquid"},
  {ItemType::MaterialItem, "material"},
  {ItemType::ObjectItem, "object"},
  {ItemType::CurrencyItem, "currency"},
  {ItemType::MiningTool, "miningtool"},
  {ItemType::Flashlight, "flashlight"},
  {ItemType::WireTool, "wiretool"},
  {ItemType::BeamMiningTool, "beamminingtool"},
  {ItemType::HarvestingTool, "harvestingtool"},
  {ItemType::TillingTool, "tillingtool"},
  {ItemType::PaintingBeamTool, "paintingbeamtool"},
  {ItemType::HeadArmor, "headarmor"},
  {ItemType::ChestArmor, "chestarmor"},
  {ItemType::LegsArmor, "legsarmor"},
  {ItemType::BackArmor, "backarmor"},
  {ItemType::Consumable, "consumable"},
  {ItemType::Blueprint, "blueprint"},
  {ItemType::Codex, "codex"},
  {ItemType::InspectionTool, "inspectiontool"},
  {ItemType::InstrumentItem, "instrument"},
  {ItemType::ThrownItem, "thrownitem"},
  {ItemType::UnlockItem, "unlockitem"},
  {ItemType::ActiveItem, "activeitem"},
  {ItemType::AugmentItem, "augmentitem"}
};

// ---- re limbo (doc/combat/limbo.md) ------------------------------------------
// Data-driven rules from /items/re_limbo.config, evaluated once per item when
// the database is built.

namespace {
  // Case-insensitive wildcard match on lowercased utf8: '*' any run, '?' any one byte.
  bool limboGlobMatch(std::string const& pattern, std::string const& text) {
    size_t p = 0, t = 0, star = NPos, mark = 0;
    while (t < text.size()) {
      if (p < pattern.size() && (pattern[p] == '?' || pattern[p] == text[t])) {
        ++p;
        ++t;
      } else if (p < pattern.size() && pattern[p] == '*') {
        star = p++;
        mark = t;
      } else if (star != NPos) {
        p = star + 1;
        t = ++mark;
      } else {
        return false;
      }
    }
    while (p < pattern.size() && pattern[p] == '*')
      ++p;
    return p == pattern.size();
  }

  List<std::string> limboPatterns(Json const& value) {
    List<std::string> res;
    if (value.isType(Json::Type::Array)) {
      for (auto const& v : value.iterateArray())
        res.append(v.toString().toLower().utf8());
    } else {
      res.append(value.toString().toLower().utf8());
    }
    return res;
  }

  bool limboAnyMatch(List<std::string> const& patterns, std::string const& text) {
    for (auto const& pattern : patterns)
      if (limboGlobMatch(pattern, text))
        return true;
    return false;
  }
}

struct ItemDatabase::LimboRules {
  // Everything lowercased
  struct Subject {
    std::string name;
    std::string category;
    std::string type;
    std::string path;
    std::string builder;
    List<std::string> itemTags;
    bool twoHanded = false;
  };

  struct Rule {
    // Matchers present in the rule must all match (AND); inside one matcher any
    // of the listed patterns may match (OR).  A rule without matchers never
    // matches.
    Maybe<List<std::string>> name;
    Maybe<List<std::string>> category;
    Maybe<List<std::string>> itemTags;
    Maybe<List<std::string>> type;
    Maybe<List<std::string>> path;
    Maybe<List<std::string>> builder;
    Maybe<bool> twoHanded;
    List<Rule> except;

    Rule(Json const& config, String const& where) {
      for (auto const& pair : config.iterateObject()) {
        String const& key = pair.first;
        if (key == "name")
          name = limboPatterns(pair.second);
        else if (key == "category")
          category = limboPatterns(pair.second);
        else if (key == "itemTags")
          itemTags = limboPatterns(pair.second);
        else if (key == "type")
          type = limboPatterns(pair.second);
        else if (key == "path")
          path = limboPatterns(pair.second);
        else if (key == "builder")
          builder = limboPatterns(pair.second);
        else if (key == "twoHanded")
          twoHanded = pair.second.toBool();
        else if (key == "except") {
          for (auto const& e : pair.second.iterateArray())
            except.append(Rule(e, where));
        } else if (key != "comment")
          Logger::warn("ItemDatabase: unknown key '{}' in {} rule of /items/re_limbo.config", key, where);
      }
      if (!hasMatchers())
        Logger::warn("ItemDatabase: {} rule of /items/re_limbo.config has no matchers and is ignored", where);
    }

    bool hasMatchers() const {
      return name || category || itemTags || type || path || builder || twoHanded;
    }

    bool matches(Subject const& subject) const {
      if (!hasMatchers())
        return false;
      if (type && !limboAnyMatch(*type, subject.type))
        return false;
      if (twoHanded && *twoHanded != subject.twoHanded)
        return false;
      if (category && !limboAnyMatch(*category, subject.category))
        return false;
      if (name && !limboAnyMatch(*name, subject.name))
        return false;
      if (itemTags) {
        bool any = false;
        for (auto const& tag : subject.itemTags) {
          if (limboAnyMatch(*itemTags, tag)) {
            any = true;
            break;
          }
        }
        if (!any)
          return false;
      }
      if (path && !limboAnyMatch(*path, subject.path))
        return false;
      if (builder && !limboAnyMatch(*builder, subject.builder))
        return false;
      for (auto const& e : except)
        if (e.matches(subject))
          return false;
      return true;
    }
  };

  static bool anyMatches(List<Rule> const& rules, Subject const& subject) {
    for (auto const& rule : rules)
      if (rule.matches(subject))
        return true;
    return false;
  }

  List<Rule> removed;
  List<Rule> forceTwoHanded;
  size_t forcedCount = 0;
};

uint64_t ItemDatabase::getCountOfItem(List<ItemPtr> const& bag, ItemDescriptor const& item, bool exactMatch) {
  auto normalizedBag = normalizeBag(bag);
  return getCountOfItem(normalizedBag, item, exactMatch);
}

uint64_t ItemDatabase::getCountOfItem(HashMap<ItemDescriptor, uint64_t> const& bag, ItemDescriptor const& item, bool exactMatch) {
  ItemDescriptor matchItem = exactMatch ? item.singular() : ItemDescriptor(item.name(), 1);
  if (!bag.contains(matchItem)) {
    return 0;
  } else {
    return bag.get(matchItem);
  }
}

HashMap<ItemDescriptor, uint64_t> ItemDatabase::normalizeBag(List<ItemPtr> const& bag) {
  HashMap<ItemDescriptor, uint64_t> normalizedBag;
  for (auto const& item : bag) {
    if (!item)
      continue;

    normalizedBag[ItemDescriptor(item->name(), 1)] += item->count();

    if (!item->parameters().toObject().empty())
      normalizedBag[ItemDescriptor(item->name(), 1, item->parameters())] += item->count();
  }

  return normalizedBag;
}

HashSet<ItemRecipe> ItemDatabase::recipesFromSubset(HashMap<ItemDescriptor, uint64_t> const& normalizedBag, StringMap<uint64_t> const& availableCurrencies, HashSet<ItemRecipe> const& subset) {
  HashSet<ItemRecipe> res;
  for (auto const& recipe : subset) {
    // add this recipe if we can make it.
    if (canMakeRecipe(recipe, normalizedBag, availableCurrencies))
      res.add(recipe);
  }

  return res;
}

HashSet<ItemRecipe> ItemDatabase::recipesFromSubset(HashMap<ItemDescriptor, uint64_t> const& normalizedBag, StringMap<uint64_t> const& availableCurrencies,
    HashSet<ItemRecipe> const& subset, StringSet const& allowedTypes) {
  HashSet<ItemRecipe> res;
  for (auto const& recipe : subset) {
    // is it the right kind of recipe for this check ?
    if (recipe.groups.hasIntersection(allowedTypes) || allowedTypes.empty() || recipe.groups.empty()) {
      // do we have the ingredients to make it.
      if (canMakeRecipe(recipe, normalizedBag, availableCurrencies)) {
        res.add(recipe);
      }
    }
  }

  return res;
}

String ItemDatabase::guiFilterString(ItemPtr const& item) {
  return (item->name() + item->friendlyName() + item->description()).toLower().splitAny(" ,.?*\\+/|\t").join("");
}

bool ItemDatabase::canMakeRecipe(ItemRecipe const& recipe, HashMap<ItemDescriptor, uint64_t> const& availableIngredients, StringMap<uint64_t> const& availableCurrencies) {
  for (auto const& p : recipe.currencyInputs) {
    if (availableCurrencies.value(p.first, 0) < p.second)
      return false;
  }

  for (auto const& input : recipe.inputs) {
    ItemDescriptor matchInput = recipe.matchInputParameters ? input.singular() : ItemDescriptor(input.name(), 1);
    if (availableIngredients.value(matchInput) < input.count())
      return false;
  }

  return true;
}

ItemDatabase::ItemDatabase()
  : m_luaRoot(make_shared<LuaRoot>()), m_rebuilder(make_shared<Rebuilder>("item")) {
  loadLimboRules();
  scanItems();
  addObjectItems();
  addCodexes();
  scanRecipes();
  addBlueprints();
  if (m_limboRules) {
    Logger::info("ItemDatabase: re limbo removed {} items and forces {} items two-handed (/items/re_limbo.config)",
        m_removedItems.size(), m_limboRules->forcedCount);
    // only needed while scanning
    m_limboRules.reset();
  }
}

void ItemDatabase::cleanup() {
  {
    MutexLocker locker(m_cacheMutex);
    m_itemCache.cleanup([](ItemCacheEntry const&, ItemPtr const& item) {
      return !item.unique();
    });
  }
}

ItemPtr ItemDatabase::diskLoad(Json const& diskStore) const {
  if (diskStore) {
    return item(ItemDescriptor::loadStore(diskStore));
  } else {
    return {};
  }
}

ItemPtr ItemDatabase::fromJson(Json const& spec) const {
  return item(ItemDescriptor(spec));
}

Json ItemDatabase::diskStore(ItemConstPtr const& itemPtr) const {
  if (itemPtr)
    return itemPtr->descriptor().diskStore();
  else
    return Json();
}

Json ItemDatabase::toJson(ItemConstPtr const& itemPtr) const {
  if (itemPtr)
    return itemPtr->descriptor().toJson();
  else
    return Json();
}

bool ItemDatabase::hasItem(String const& itemName) const {
  return m_items.contains(itemName);
}

bool ItemDatabase::isRemovedItem(String const& itemName) const {
  return m_removedItems.contains(itemName);
}

StringList ItemDatabase::removedItems() const {
  return m_removedItems.keys();
}

bool ItemDatabase::isForcedTwoHanded(String const& itemName) const {
  if (auto p = m_items.ptr(itemName))
    return p->forceTwoHanded;
  return false;
}

ItemType ItemDatabase::itemType(String const& itemName) const {
  return itemData(itemName).type;
}

String ItemDatabase::itemFriendlyName(String const& itemName) const {
  return itemData(itemName).friendlyName;
}

StringSet ItemDatabase::itemTags(String const& itemName) const {
  return itemData(itemName).itemTags;
}

ItemDatabase::ItemConfig ItemDatabase::itemConfig(String const& itemName, Json parameters, Maybe<float> level, Maybe<uint64_t> seed) const {
  auto const& data = itemData(itemName);

  ItemConfig itemConfig;
  if (data.assetsConfig)
    itemConfig.config = Root::singleton().assets()->json(*data.assetsConfig);
  itemConfig.directory = data.directory;
  itemConfig.config = jsonMerge(itemConfig.config, data.customConfig);
  itemConfig.parameters = parameters;

  // re limbo: the build script sees the item as two-handed already...
  if (data.forceTwoHanded)
    itemConfig.config = itemConfig.config.set("twoHanded", true);

  if (auto builder = itemConfig.config.optString("builder")) {
    RecursiveMutexLocker locker(m_luaMutex);
    auto context = m_luaRoot->createContext(*builder);
    context.setCallbacks("root", LuaBindings::makeRootCallbacks());
    context.setCallbacks("sb", LuaBindings::makeUtilityCallbacks());
    luaTie(itemConfig.config, itemConfig.parameters) = context.invokePath<LuaTupleReturn<Json, Json>>(
        "build", itemConfig.directory, itemConfig.config, itemConfig.parameters, level, seed);

    // ...and whatever the build script returned still is.  This is the single
    // point every item config passes through (Item reads twoHanded with
    // instanceValue, i.e. parameters first, then config).
    if (data.forceTwoHanded) {
      if (itemConfig.config.isType(Json::Type::Object) && itemConfig.config.get("twoHanded", Json()) != Json(true))
        itemConfig.config = itemConfig.config.set("twoHanded", true);
    }
  }

  // An explicit per-instance "twoHanded": false (saved items, script-made
  // descriptors) must not win over the rule either.
  if (data.forceTwoHanded && itemConfig.parameters.isType(Json::Type::Object)) {
    auto parameter = itemConfig.parameters.get("twoHanded", Json());
    if (!parameter.isNull() && parameter != Json(true))
      itemConfig.parameters = itemConfig.parameters.set("twoHanded", true);
  }

  return itemConfig;
}

Maybe<String> ItemDatabase::itemFile(String const& itemName) const {
  if (!hasItem(itemName)) {
    return {};
  }
  auto const& data = itemData(itemName);
  return data.directory + data.filename;
}

ItemPtr ItemDatabase::itemShared(ItemDescriptor descriptor, Maybe<float> level, Maybe<uint64_t> seed) const {
  if (!descriptor)
    return {};

  ItemCacheEntry entry{ descriptor, level, seed };
  MutexLocker locker(m_cacheMutex);
  if (ItemPtr* cached = m_itemCache.ptr(entry))
    return *cached;
  else {
    locker.unlock();

    ItemPtr item = tryCreateItem(descriptor, level, seed);
    if (!item) // removed by re limbo
      return {};
    get<2>(entry) = item->parameters().optUInt("seed"); // Seed could've been changed by the buildscript

    locker.lock();
    return m_itemCache.get(entry, [&](ItemCacheEntry const&) -> ItemPtr { return std::move(item); });
  }
}

ItemPtr ItemDatabase::item(ItemDescriptor descriptor, Maybe<float> level, Maybe<uint64_t> seed, bool ignoreInvalid) const {
  if (!descriptor)
    return {};
  else
    return tryCreateItem(descriptor, level, seed, ignoreInvalid);
}

bool ItemDatabase::hasRecipeToMake(ItemDescriptor const& item) const {
  auto si = item.singular();
  for (auto const& recipe : m_recipes)
    if (recipe.output.singular() == si)
      return true;
  return false;
}

bool ItemDatabase::hasRecipeToMake(ItemDescriptor const& item, StringSet const& allowedTypes) const {
  auto si = item.singular();
  for (auto const& recipe : m_recipes)
    if (recipe.output.singular() == si)
      for (auto allowedType : allowedTypes)
        if (recipe.groups.contains(allowedType))
          return true;
  return false;
}

HashSet<ItemRecipe> ItemDatabase::recipesForOutputItem(String itemName) const {
  HashSet<ItemRecipe> result;
  for (auto const& recipe : m_recipes)
    if (recipe.output.name() == itemName)
      result.add(recipe);
  return result;
}

HashSet<ItemRecipe> ItemDatabase::recipesFromBagContents(List<ItemPtr> const& bag, StringMap<uint64_t> const& availableCurrencies) const {
  auto normalizedBag = normalizeBag(bag);
  return recipesFromBagContents(normalizedBag, availableCurrencies);
}

HashSet<ItemRecipe> ItemDatabase::recipesFromBagContents(HashMap<ItemDescriptor, uint64_t> const& bag, StringMap<uint64_t> const& availableCurrencies) const {
  return recipesFromSubset(bag, availableCurrencies, m_recipes);
}

HashSet<ItemRecipe> ItemDatabase::recipesFromBagContents(List<ItemPtr> const& bag, StringMap<uint64_t> const& availableCurrencies, StringSet const& allowedTypes) const {
  auto normalizedBag = normalizeBag(bag);
  return recipesFromBagContents(normalizedBag, availableCurrencies, allowedTypes);
}

HashSet<ItemRecipe> ItemDatabase::recipesFromBagContents(HashMap<ItemDescriptor, uint64_t> const& bag, StringMap<uint64_t> const& availableCurrencies, StringSet const& allowedTypes) const {
  return recipesFromSubset(bag, availableCurrencies, m_recipes, allowedTypes);
}

uint64_t ItemDatabase::maxCraftableInBag(List<ItemPtr> const& bag, StringMap<uint64_t> const& availableCurrencies, ItemRecipe const& recipe) const {
  auto normalizedBag = normalizeBag(bag);

  return maxCraftableInBag(normalizedBag, availableCurrencies, recipe);
}

uint64_t ItemDatabase::maxCraftableInBag(HashMap<ItemDescriptor, uint64_t> const& bag, StringMap<uint64_t> const& availableCurrencies, ItemRecipe const& recipe) const {
  uint64_t res = highest<uint64_t>();

  for (auto const& p : recipe.currencyInputs) {
    uint64_t available = availableCurrencies.value(p.first, 0);
    if (available == 0)
      return 0;
    else if (p.second > 0)
      res = min(available / p.second, res);
  }

  for (auto const& input : recipe.inputs) {
    if (!bag.contains(input.singular()))
      return 0;
    else if (input.count() > 0)
      res = min(bag.get(input.singular()) / input.count(), res);
  }

  return res;
}

ItemRecipe ItemDatabase::getPreciseRecipeForMaterials(String const& group, List<ItemPtr> const& bag, StringMap<uint64_t> const& availableCurrencies) const {
  // picks the recipe that:
  // * can be crafted (duh)
  // * uses all the input material types
  // * uses the most materials (if recipes exist with the same input materials)

  auto options = recipesFromBagContents(bag, availableCurrencies);
  ItemRecipe result;
  int ingredientsCount = 0;
  for (auto const& recipe : options) {
    if (!recipe.groups.contains(group))
      continue;
    bool usesAllItemTypes = true;
    for (auto const& item : bag) {
      bool match = false;
      for (auto const& input : recipe.inputs)
        if (item->matches(input, recipe.matchInputParameters))
          match = true;
      if (!match)
        usesAllItemTypes = false;
    }
    if (!usesAllItemTypes)
      continue;
    int count = 0;
    for (auto const& input : recipe.inputs)
      count += input.count();
    if (count > ingredientsCount)
      result = recipe;
  }
  return result;
}

ItemRecipe ItemDatabase::parseRecipe(Json const& config) const {
  ItemRecipe res;
  // re limbo: a recipe that makes or needs a removed item does not exist
  if (recipeUsesRemovedItem(config))
    return res;
  try {
    res.currencyInputs = jsonToMapV<StringMap<uint64_t>>(config.get("currencyInputs", JsonObject()), mem_fn(&Json::toUInt));

    // parse currency items into currency inputs
    for (auto input : config.getArray("input")) {
      auto id = ItemDescriptor(input);
      if (itemType(id.name()) == ItemType::CurrencyItem) {
        auto currencyItem = as<CurrencyItem>(itemShared(id));
        res.currencyInputs[currencyItem->currencyType()] += currencyItem->totalValue();
      } else {
        res.inputs.push_back(id);
      }
    }

    res.output = ItemDescriptor(config.get("output"));
    res.duration = config.getFloat("duration", Root::singleton().assets()->json("/items/defaultParameters.config:defaultCraftDuration").toFloat());
    res.groups = StringSet::from(jsonToStringList(config.get("groups", JsonArray())));
    if (auto item = ItemDatabase::itemShared(res.output)) {
      res.outputRarity = item->rarity();
      res.guiFilterString = guiFilterString(item);
    }
    res.collectables = jsonToMapV<StringMap<String>>(config.get("collectables", JsonObject()), mem_fn(&Json::toString));
    res.matchInputParameters = config.getBool("matchInputParameters", false);

  } catch (JsonException const& e) {
    throw RecipeException(strf("Recipe missing required ingredient: {}", outputException(e, false)));
  }

  return res;
}

HashSet<ItemRecipe> const& ItemDatabase::allRecipes() const {
  return m_recipes;
}

HashSet<ItemRecipe> ItemDatabase::allRecipes(StringSet const& types) const {
  HashSet<ItemRecipe> res;
  for (auto const& i : m_recipes) {
    if (i.groups.hasIntersection(types))
      res.add(i);
  }
  return res;
}

ItemPtr ItemDatabase::applyAugment(ItemPtr const item, AugmentItem* augment) const {
  if (item) {
    RecursiveMutexLocker locker(m_luaMutex);
    LuaBaseComponent script;
    script.setLuaRoot(m_luaRoot);
    script.setScripts(augment->augmentScripts());
    script.addCallbacks("item", LuaBindings::makeItemCallbacks(augment));
    script.addCallbacks("config", LuaBindings::makeConfigCallbacks(bind(&Item::instanceValue, augment, _1, _2)));
    script.init();
    auto luaResult = script.invoke<LuaTupleReturn<Json, Maybe<uint64_t>>>("apply", item->descriptor().toJson());
    script.uninit();
    locker.unlock();

    if (luaResult) {
      if (!get<0>(*luaResult).isNull()) {
        auto augmented = ItemDatabase::item(ItemDescriptor(get<0>(*luaResult)));
        if (!augmented) // result was removed by re limbo: leave item and augment alone
          return item;
        augment->take(get<1>(*luaResult).value(1));
        return augmented;
      }
    }
  }

  return item;
}

bool ItemDatabase::ageItem(ItemPtr& item, double aging) const {
  if (!item)
    return false;

  auto const& itemData = ItemDatabase::itemData(item->name());
  if (itemData.agingScripts.empty())
    return false;

  ItemDescriptor original = item->descriptor();

  RecursiveMutexLocker locker(m_luaMutex);
  LuaBaseComponent script;
  script.setLuaRoot(m_luaRoot);
  script.setScripts(itemData.agingScripts);
  script.init();
  auto aged = script.invoke<Json>("ageItem", original.toJson(), aging).apply(construct<ItemDescriptor>());
  script.uninit();
  locker.unlock();

  if (aged && *aged != original) {
    if (auto agedItem = ItemDatabase::item(*aged)) {
      item = agedItem;
      return true;
    }
  }

  return false;
}

List<String> ItemDatabase::allItems() const {
  return m_items.keys();
}

ItemPtr ItemDatabase::createItem(ItemType type, ItemConfig const& config) {
  switch (type) {
    case ItemType::Generic:
      return make_shared<GenericItem>(config.config, config.directory, config.parameters);
    case ItemType::LiquidItem:
      return make_shared<LiquidItem>(config.config, config.directory, config.parameters);
    case ItemType::MaterialItem:
      return make_shared<MaterialItem>(config.config, config.directory, config.parameters);
    case ItemType::ObjectItem:
      return make_shared<ObjectItem>(config.config, config.directory, config.parameters);
    case ItemType::CurrencyItem:
      return make_shared<CurrencyItem>(config.config, config.directory);
    case ItemType::MiningTool:
      return make_shared<MiningTool>(config.config, config.directory, config.parameters);
    case ItemType::Flashlight:
      return make_shared<Flashlight>(config.config, config.directory, config.parameters);
    case ItemType::WireTool:
      return make_shared<WireTool>(config.config, config.directory, config.parameters);
    case ItemType::BeamMiningTool:
      return make_shared<BeamMiningTool>(config.config, config.directory, config.parameters);
    case ItemType::PaintingBeamTool:
      return make_shared<PaintingBeamTool>(config.config, config.directory, config.parameters);
    case ItemType::TillingTool:
      return make_shared<TillingTool>(config.config, config.directory, config.parameters);
    case ItemType::HarvestingTool:
      return make_shared<HarvestingTool>(config.config, config.directory, config.parameters);
    case ItemType::HeadArmor:
      return make_shared<HeadArmor>(config.config, config.directory, config.parameters);
    case ItemType::ChestArmor:
      return make_shared<ChestArmor>(config.config, config.directory, config.parameters);
    case ItemType::LegsArmor:
      return make_shared<LegsArmor>(config.config, config.directory, config.parameters);
    case ItemType::BackArmor:
      return make_shared<BackArmor>(config.config, config.directory, config.parameters);
    case ItemType::Consumable:
      return make_shared<ConsumableItem>(config.config, config.directory, config.parameters);
    case ItemType::Blueprint:
      return make_shared<BlueprintItem>(config.config, config.directory, config.parameters);
    case ItemType::Codex:
      return make_shared<CodexItem>(config.config, config.directory, config.parameters);
    case ItemType::InspectionTool:
      return make_shared<InspectionTool>(config.config, config.directory, config.parameters);
    case ItemType::InstrumentItem:
      return make_shared<InstrumentItem>(config.config, config.directory, config.parameters);
    case ItemType::ThrownItem:
      return make_shared<ThrownItem>(config.config, config.directory, config.parameters);
    case ItemType::UnlockItem:
      return make_shared<UnlockItem>(config.config, config.directory, config.parameters);
    case ItemType::ActiveItem:
      return make_shared<ActiveItem>(config.config, config.directory, config.parameters);
    case ItemType::AugmentItem:
      return make_shared<AugmentItem>(config.config, config.directory, config.parameters);
    default:
      throw ItemException(strf("Unknown item type {}", (int)type));
  }
}

ItemPtr ItemDatabase::tryCreateItem(ItemDescriptor const& descriptor, Maybe<float> level, Maybe<uint64_t> seed, bool ignoreInvalid) const {
  ItemPtr result;
  ItemDescriptor newDescriptor = descriptor;

  try {
    if (newDescriptor.name() == "perfectlygenericitem" && newDescriptor.parameters().contains("genericItemStorage"))
      newDescriptor = ItemDescriptor(descriptor.parameters().get("genericItemStorage"));
    // re limbo: removed items yield nothing.  This is not an error: no log, no
    // rebuild scripts, no perfectlygenericitem stand-in.
    if (m_removedItems.contains(newDescriptor.name())) {
      if (ignoreInvalid)
        throw ItemException::format("Item '{}' has been removed from the game (/items/re_limbo.config)", newDescriptor.name());
      return {};
    }
    result = createItem(m_items.get(newDescriptor.name()).type, itemConfig(newDescriptor.name(), newDescriptor.parameters(), level, seed));
    result->setCount(descriptor.count());
  } catch (std::exception const& e) {
    if (!ignoreInvalid) {
      bool success = m_rebuilder->rebuild(descriptor.toJson(), strf("{}", outputException(e, false)), [&](Json const& store) -> String {
        try {
          ItemDescriptor newDescriptor(store);
          if (m_removedItems.contains(newDescriptor.name())) {
            result.reset();
            return {};
          }
          result = createItem(m_items.get(newDescriptor.name()).type, itemConfig(newDescriptor.name(), newDescriptor.parameters(), level, seed));
          result->setCount(newDescriptor.count());
        }
        catch (std::exception const& e) {
          return strf("{}", outputException(e, false));
        }
        return {};
      });

      if (!success) {
        if (descriptor.name() == "perfectlygenericitem") {
          Logger::error("Could not re-instantiate item '{}'. {}", descriptor, outputException(e, false));
          result = createItem(m_items.get("perfectlygenericitem").type, itemConfig("perfectlygenericitem", descriptor.parameters(), level, seed));
          result->setCount(descriptor.count());
        } else {
          Logger::error("Could not instantiate item '{}'. {}", descriptor, outputException(e, false));
          result = createItem(m_items.get("perfectlygenericitem").type, itemConfig("perfectlygenericitem", JsonObject({
            {"genericItemStorage", descriptor.toJson().eraseKey("count")},
            {"shortdescription", descriptor.name()},
            {"description", "Reinstall the parent mod to return this item to normal"}
          }), {}, {}));
          result->setCount(descriptor.count());
        }
      }
    } else
      throw;
  }
  return result;
}

ItemDatabase::ItemData const& ItemDatabase::itemData(String const& name) const {
  if (auto p = m_items.ptr(name))
    return *p;
  // re limbo: metadata of removed items stays available
  if (auto p = m_removedItems.ptr(name))
    return *p;
  throw ItemException::format("No such item '{}'", name);
}

ItemRecipe ItemDatabase::makeRecipe(List<ItemDescriptor> inputs, ItemDescriptor output, float duration, StringSet groups) const {
  ItemRecipe res;
  res.inputs = std::move(inputs);
  res.output = std::move(output);
  res.duration = duration;
  res.groups = std::move(groups);
  if (auto item = ItemDatabase::itemShared(res.output)) {
    res.outputRarity = item->rarity();
    res.guiFilterString = guiFilterString(item);
  }
  return res;
}

void ItemDatabase::addItemSet(ItemType type, String const& extension) {
  auto assets = Root::singleton().assets();
  for (auto& file : assets->scanExtension(extension)) {
    ItemData data;
    try {
      auto config = assets->json(file);
      data.type = type;
      data.assetsConfig = file;
      data.name = config.get("itemName").toString();
      data.friendlyName = config.getString("shortdescription", {});
      data.itemTags = config.opt("itemTags").apply(jsonToStringSet).value();
      data.agingScripts = config.opt("itemAgingScripts").apply(jsonToStringList).value();
      data.directory = AssetPath::directory(file);
      data.filename = AssetPath::filename(file);

      data.agingScripts = data.agingScripts.transformed(bind(&AssetPath::relativeTo, data.directory, _1));
    } catch (std::exception const& e) {
      throw ItemException(strf("Could not load item asset {}", file), e);
    }

    if (m_items.contains(data.name) || m_removedItems.contains(data.name))
      throw ItemException(strf("Duplicate item name '{}' found", data.name));

    registerItem(std::move(data), assets->json(file), file);
  }
}

void ItemDatabase::loadLimboRules() {
  auto assets = Root::singleton().assets();
  String const path = "/items/re_limbo.config";
  if (!assets->assetExists(path))
    return;

  try {
    auto config = assets->json(path);
    auto rules = make_shared<LimboRules>();
    for (auto const& rule : config.getArray("removed", {}))
      rules->removed.append(LimboRules::Rule(rule, "removed"));
    for (auto const& rule : config.getArray("forceTwoHanded", {}))
      rules->forceTwoHanded.append(LimboRules::Rule(rule, "forceTwoHanded"));
    if (!rules->removed.empty() || !rules->forceTwoHanded.empty())
      m_limboRules = std::move(rules);
  } catch (std::exception const& e) {
    Logger::error("ItemDatabase: could not load {}, no limbo rules applied: {}", path, outputException(e, false));
  }
}

void ItemDatabase::registerItem(ItemData data, Json const& config, String const& assetPath) {
  if (m_limboRules) {
    LimboRules::Subject subject;
    subject.name = data.name.toLower().utf8();
    subject.type = ItemTypeNames.getRight(data.type).toLower().utf8();
    subject.path = assetPath.toLower().utf8();
    if (auto category = config.get("category", Json()); category.isType(Json::Type::String))
      subject.category = category.toString().toLower().utf8();
    if (auto builder = config.get("builder", Json()); builder.isType(Json::Type::String))
      subject.builder = AssetPath::relativeTo(data.directory, builder.toString()).toLower().utf8();
    if (auto twoHanded = config.get("twoHanded", Json()); twoHanded.isType(Json::Type::Bool))
      subject.twoHanded = twoHanded.toBool();
    for (auto const& tag : data.itemTags)
      subject.itemTags.append(tag.toLower().utf8());

    if (LimboRules::anyMatches(m_limboRules->removed, subject)) {
      m_removedItems[data.name] = std::move(data);
      return;
    }
    if (LimboRules::anyMatches(m_limboRules->forceTwoHanded, subject)) {
      data.forceTwoHanded = true;
      ++m_limboRules->forcedCount;
    }
  }

  String name = data.name;
  m_items[name] = std::move(data);
}

bool ItemDatabase::recipeUsesRemovedItem(Json const& recipeConfig) const {
  if (m_removedItems.empty())
    return false;
  try {
    if (m_removedItems.contains(ItemDescriptor(recipeConfig.get("output", Json())).name()))
      return true;
    for (auto const& input : recipeConfig.getArray("input", {}))
      if (m_removedItems.contains(ItemDescriptor(input).name()))
        return true;
  } catch (std::exception const&) {
    // malformed recipes are reported by parseRecipe
  }
  return false;
}

void ItemDatabase::addObjectDropItem(String const& objectPath, Json const& objectConfig) {
  auto assets = Root::singleton().assets();

  ItemData data;
  data.type = ItemType::ObjectItem;
  data.name = objectConfig.get("objectName").toString();
  data.friendlyName = objectConfig.getString("shortdescription", {});
  data.itemTags = objectConfig.opt("itemTags").apply(jsonToStringSet).value();
  data.agingScripts = objectConfig.opt("itemAgingScripts").apply(jsonToStringList).value();
  data.directory = AssetPath::directory(objectPath);
  data.filename = AssetPath::filename(objectPath);
  JsonObject customConfig = objectConfig.toObject();
  if (!customConfig.contains("inventoryIcon")) {
    customConfig["inventoryIcon"] = assets->json("/objects/defaultParameters.config:missingIcon");
    Logger::warn(strf("Missing inventoryIcon for {}, using default", data.name).c_str());
  }
  customConfig["itemName"] = data.name;
  if (!customConfig.contains("tooltipKind"))
    customConfig["tooltipKind"] = "object";

  if (!customConfig.contains("printable"))
    customConfig["printable"] = customConfig.contains("price");

  // Don't inherit object scripts. this is kind of a crappy solution to prevent
  // ObjectItems (which are firable and therefore scripted) from trying to
  // execute scripts intended for objects
  customConfig.remove("scripts");

  data.customConfig = std::move(customConfig);

  if (m_items.contains(data.name) || m_removedItems.contains(data.name))
    throw ItemException(strf("Object drop '{}' shares name with existing item", data.name));

  // objectConfig, not customConfig: data.customConfig was moved from above
  registerItem(std::move(data), objectConfig, objectPath);
}

void ItemDatabase::scanItems() {
  auto assets = Root::singleton().assets();

  List<std::pair<ItemType, String>> itemSets;
  auto scanItemType = [&itemSets, assets](ItemType type, String const& extension) {
    itemSets.append(make_pair(type, extension));
    assets->queueJsons(assets->scanExtension(extension));
  };

  scanItemType(ItemType::Generic, "item");
  scanItemType(ItemType::LiquidItem, "liqitem");
  scanItemType(ItemType::MaterialItem, "matitem");
  scanItemType(ItemType::MiningTool, "miningtool");
  scanItemType(ItemType::Flashlight, "flashlight");
  scanItemType(ItemType::WireTool, "wiretool");
  scanItemType(ItemType::BeamMiningTool, "beamaxe");
  scanItemType(ItemType::TillingTool, "tillingtool");
  scanItemType(ItemType::PaintingBeamTool, "painttool");
  scanItemType(ItemType::HarvestingTool, "harvestingtool");
  scanItemType(ItemType::HeadArmor, "head");
  scanItemType(ItemType::ChestArmor, "chest");
  scanItemType(ItemType::LegsArmor, "legs");
  scanItemType(ItemType::BackArmor, "back");
  scanItemType(ItemType::CurrencyItem, "currency");
  scanItemType(ItemType::Consumable, "consumable");
  scanItemType(ItemType::Blueprint, "blueprint");
  scanItemType(ItemType::InspectionTool, "inspectiontool");
  scanItemType(ItemType::InstrumentItem, "instrument");
  scanItemType(ItemType::ThrownItem, "thrownitem");
  scanItemType(ItemType::UnlockItem, "unlock");
  scanItemType(ItemType::ActiveItem, "activeitem");
  scanItemType(ItemType::AugmentItem, "augment");

  for (auto const& itemset : itemSets)
    addItemSet(itemset.first, itemset.second);
}

void ItemDatabase::addObjectItems() {
  auto objectDatabase = Root::singleton().objectDatabase();

  for (auto const& objectName : objectDatabase->allObjects()) {
    auto objectConfig = objectDatabase->getConfig(objectName);

    if (objectConfig->hasObjectItem)
      addObjectDropItem(objectConfig->path, objectConfig->config);
  }
}

void ItemDatabase::scanRecipes() {
  auto assets = Root::singleton().assets();

  auto& files = assets->scanExtension("recipe");
  assets->queueJsons(files);
  for (auto& file : files) {
    try {
      auto recipe = parseRecipe(assets->json(file));
      // null: the recipe makes or needs an item removed by re limbo
      if (!recipe.isNull())
        m_recipes.add(std::move(recipe));
    } catch (std::exception const& e) {
      Logger::error("Could not load recipe {}: {}", file, outputException(e, false));
    }
  }
}

void ItemDatabase::addBlueprints() {
  auto assets = Root::singleton().assets();

  for (auto const& recipe : m_recipes) {
    auto baseDesc = recipe.output;
    auto baseItem = itemShared(baseDesc);
    if (!baseItem)
      continue;

    String blueprintName = strf("{}-recipe", baseItem->name());
    if (m_items.contains(blueprintName))
      continue;

    try {
      ItemData blueprintData;

      blueprintData.type = ItemType::Blueprint;
      JsonObject configInfo;
      configInfo["recipe"] = baseDesc.singular().toJson();

      String description = assets->json("/blueprint.config:description").toString();
      description = description.replace("<item>", baseItem->friendlyName());
      configInfo["description"] = Json(description);

      String shortDesc = assets->json("/blueprint.config:shortdescription").toString();
      shortDesc = shortDesc.replace("<item>", baseItem->friendlyName());
      configInfo["shortdescription"] = Json(shortDesc);

      configInfo["category"] = assets->json("/blueprint.config:category").toString();

      blueprintData.name = blueprintName;
      blueprintData.friendlyName = shortDesc;
      configInfo["itemName"] = blueprintData.name;

      if (baseItem->instanceValue("inventoryIcon", false))
        configInfo["inventoryIcon"] = baseItem->instanceValue("inventoryIcon");

      configInfo["rarity"] = RarityNames.getRight(baseItem->rarity());

      configInfo["price"] = baseItem->price();

      blueprintData.customConfig = std::move(configInfo);
      blueprintData.directory = itemData(baseDesc.name()).directory;

      m_items[blueprintData.name] = blueprintData;
    } catch (std::exception const& e) {
      Logger::error("Could not create blueprint item from recipe: {}", outputException(e, false));
    }
  }
}

void ItemDatabase::addCodexes() {
  auto assets = Root::singleton().assets();
  auto codexConfig = assets->json("/codex.config");

  auto codexDatabase = Root::singleton().codexDatabase();
  for (auto const& codexPair : codexDatabase->codexes()) {
    String codexItemName = strf("{}-codex", codexPair.second->id());
    if (m_items.contains(codexItemName)) {
      Logger::warn("Couldn't create codex item {} because an item with that name is already defined", codexItemName);
      continue;
    }

    try {
      ItemData codexItemData;

      codexItemData.type = ItemType::Codex;
      codexItemData.name = codexItemName;
      codexItemData.friendlyName = codexPair.second->title();
      codexItemData.directory = codexPair.second->directory();
      codexItemData.filename = codexPair.second->filename();
      auto customConfig = jsonMerge(codexConfig.get("defaultItemConfig"), codexPair.second->itemConfig()).toObject();
      customConfig["itemName"] = codexItemName;
      customConfig["codexId"] = codexPair.second->id();
      customConfig["shortdescription"] = codexPair.second->title();
      customConfig["description"] = codexPair.second->description();
      customConfig["codexIcon"] = codexPair.second->icon();
      codexItemData.customConfig = customConfig;

      m_items[codexItemName] = codexItemData;
    } catch (std::exception const& e) {
      Logger::error("Could not create item for codex {}: {}", codexPair.second->id(), outputException(e, false));
    }
  }
}

}
