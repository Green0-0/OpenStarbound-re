#include "StarDebugScenarioSelect.hpp"
#include "StarGuiReader.hpp"
#include "StarRoot.hpp"
#include "StarAssets.hpp"
#include "StarAssetPath.hpp"
#include "StarJsonExtra.hpp"
#include "StarListWidget.hpp"
#include "StarLabelWidget.hpp"
#include "StarImageWidget.hpp"
#include "StarButtonWidget.hpp"
#include "StarLogging.hpp"

namespace Star {

static char const* DebugScenarioSelectConfig = "/interface/debugscenario/debugscenarioselect.config";

static bool validScenarioId(String const& id) {
  if (id.empty() || id.size() > 64 || id == "." || id == "..")
    return false;
  for (auto c : id) {
    if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.'))
      return false;
  }
  return true;
}

Json normalizeDebugScenario(Json const& definition, String const& path) {
  if (!definition.isType(Json::Type::Object))
    throw DebugScenarioException("definition is not a JSON object");

  auto assets = Root::singleton().assets();
  JsonObject d = definition.toObject();

  auto requireType = [&](JsonObject const& obj, String const& key, Json::Type type, Json def) -> Json {
    Json v = obj.value(key, def);
    if (v.isNull())
      v = def;
    if (v.type() != type && !(type == Json::Type::Float && v.isType(Json::Type::Int)))
      throw DebugScenarioException::format("'{}' must be of type {}", key, Json::typeName(type));
    return v;
  };
  auto resolve = [&](String const& asset) { return AssetPath::relativeTo(path, asset); };
  auto stringList = [&](String const& key, bool resolvePaths, bool mustExist) -> Json {
    JsonArray out;
    for (auto const& entry : requireType(d, key, Json::Type::Array, JsonArray()).iterateArray()) {
      if (!entry.isType(Json::Type::String))
        throw DebugScenarioException::format("'{}' must be a list of strings", key);
      String s = resolvePaths ? resolve(entry.toString()) : entry.toString();
      if (mustExist && !assets->assetExists(s))
        throw DebugScenarioException::format("'{}': asset '{}' does not exist", key, s);
      out.append(s);
    }
    return out;
  };

  String fileId = AssetPath::filename(path);
  if (auto dot = fileId.findLast("."); dot != NPos)
    fileId = fileId.substr(0, dot);
  String id = requireType(d, "id", Json::Type::String, fileId).toString();
  if (!validScenarioId(id))
    throw DebugScenarioException::format("invalid id '{}' (allowed: letters, digits, '_', '-', '.')", id);
  d["id"] = id;
  d["path"] = path;
  d["name"] = requireType(d, "name", Json::Type::String, id);
  d["description"] = requireType(d, "description", Json::Type::String, "");
  d["category"] = requireType(d, "category", Json::Type::String, "Other");
  d["order"] = requireType(d, "order", Json::Type::Float, 0.0);

  if (auto icon = d.maybe("icon")) {
    if (icon->isType(Json::Type::String) && !icon->toString().empty()) {
      String iconPath = resolve(icon->toString());
      if (assets->assetExists(AssetPath::split(iconPath).basePath))
        d["icon"] = iconPath;
      else {
        Logger::warn("DebugScenario: '{}': icon '{}' does not exist, ignoring it", path, iconPath);
        d.remove("icon");
      }
    } else {
      d.remove("icon");
    }
  }

  JsonObject player = requireType(d, "player", Json::Type::Object, JsonObject()).toObject();
  String mode = requireType(player, "mode", Json::Type::String, "temporary").toString();
  if (mode != "temporary" && mode != "select")
    throw DebugScenarioException::format("player.mode must be \"temporary\" or \"select\", not '{}'", mode);
  player["mode"] = mode;
  d["player"] = player;

  JsonObject universe = requireType(d, "universe", Json::Type::Object, JsonObject()).toObject();
  universe["persistent"] = requireType(universe, "persistent", Json::Type::Bool, false);
  d["universe"] = universe;

  if (auto world = d.maybe("world"); world && !world->isNull()) {
    if (!world->isType(Json::Type::Object))
      throw DebugScenarioException("'world' must be an object");
    JsonObject w = world->toObject();
    String type = requireType(w, "type", Json::Type::String, "ship").toString();
    if (type == "instance") {
      if (requireType(w, "name", Json::Type::String, "").toString().empty())
        throw DebugScenarioException("world type 'instance' needs 'name'");
    } else if (type == "celestial") {
      if (requireType(w, "coordinate", Json::Type::String, "").toString().empty())
        throw DebugScenarioException("world type 'celestial' needs 'coordinate'");
    } else if (type == "warp") {
      if (requireType(w, "warp", Json::Type::String, "").toString().empty())
        throw DebugScenarioException("world type 'warp' needs 'warp' (a warp string)");
    } else if (type != "ship") {
      throw DebugScenarioException::format("unknown world type '{}' (ship, instance, celestial, warp)", type);
    }
    if (auto spawn = w.maybe("spawn"); spawn && !spawn->isNull()) {
      if (!spawn->isType(Json::Type::Array) || spawn->size() != 2)
        throw DebugScenarioException("world.spawn must be [x, y]");
    }
    w["type"] = type;
    d["world"] = w;
  } else {
    d.remove("world");
  }

  d["scripts"] = stringList("scripts", true, true);
  d["serverScripts"] = stringList("serverScripts", true, true);
  d["bindings"] = stringList("bindings", false, false);
  d["hud"] = requireType(d, "hud", Json::Type::Bool, true);
  d["config"] = requireType(d, "config", Json::Type::Object, JsonObject());

  return d;
}

List<DebugScenarioListing> scanDebugScenarios() {
  List<DebugScenarioListing> result;
  auto assets = Root::singleton().assets();

  StringList paths;
  try {
    for (auto const& path : assets->scanExtension("debugscenario"))
      paths.append(path);
  } catch (std::exception const& e) {
    Logger::error("DebugScenario: cannot scan for .debugscenario assets: {}", outputException(e, false));
  }
  paths.sort();

  StringMap<String> seenIds;
  for (auto const& path : paths) {
    DebugScenarioListing listing;
    listing.path = path;
    try {
      listing.definition = normalizeDebugScenario(assets->json(path), path);
      String id = listing.definition.getString("id");
      if (auto other = seenIds.maybe(id)) {
        listing.error = String(strf("duplicate id '{}' (also used by {})", id, *other));
      } else {
        seenIds[id] = path;
      }
    } catch (std::exception const& e) {
      listing.error = String(strf("{}", outputException(e, false)));
      Logger::warn("DebugScenario: '{}' cannot be used: {}", path, *listing.error);
    }
    result.append(std::move(listing));
  }

  auto key = [](DebugScenarioListing const& l) {
    if (!l.definition.isType(Json::Type::Object))
      return std::make_tuple(String("~invalid"), 0.0, l.path.toLower());
    return std::make_tuple(l.definition.getString("category").toLower(), l.definition.getDouble("order"), l.definition.getString("name").toLower());
  };
  result.sort([&](DebugScenarioListing const& a, DebugScenarioListing const& b) { return key(a) < key(b); });
  return result;
}

DebugScenarioSelectPane::DebugScenarioSelectPane(LaunchCallback launchCallback)
  : m_launchCallback(std::move(launchCallback)) {
  m_config = Root::singleton().assets()->json(DebugScenarioSelectConfig);

  GuiReader reader;
  reader.registerCallback("launch", [this](Widget*) { launch(); });
  reader.construct(m_config.get("paneLayout"), this);

  m_list = fetchChild<ListWidget>("scenarioArea.scenarioList");
  m_list->setCallback([this](Widget*) { selectionChanged(); });
}

void DebugScenarioSelectPane::refresh() {
  m_list->clear();
  m_rows.clear();
  m_selected.reset();

  auto listings = scanDebugScenarios();
  String categoryColor = m_config.getString("categoryColor", "");
  String invalidColor = m_config.getString("invalidColor", "");

  Maybe<String> currentCategory;
  for (auto const& listing : listings) {
    String category = listing.definition.isType(Json::Type::Object) ? listing.definition.getString("category") : "Invalid";
    if (!currentCategory || *currentCategory != category) {
      currentCategory = category;
      auto header = m_list->addItem();
      header->fetchChild<LabelWidget>("name")->setText(categoryColor + category);
      m_list->setEnabled(m_list->listSize() - 1, false);
      m_rows.append({});
    }

    auto item = m_list->addItem();
    if (listing.definition.isType(Json::Type::Object)) {
      String name = listing.definition.getString("name");
      item->fetchChild<LabelWidget>("name")->setText(listing.error ? invalidColor + name : name);
      if (auto icon = listing.definition.optString("icon"))
        item->fetchChild<ImageWidget>("icon")->setImage(*icon);
    } else {
      item->fetchChild<LabelWidget>("name")->setText(invalidColor + AssetPath::filename(listing.path));
    }
    m_rows.append(listing);
  }

  fetchChild<LabelWidget>("emptyLabel")->setText(listings.empty() ? m_config.getString("emptyText", "") : "");
  showDetails({});
}

void DebugScenarioSelectPane::selectionChanged() {
  size_t index = m_list->selectedItem();
  if (index == NPos || index >= m_rows.size() || !m_rows[index]) {
    showDetails({});
    return;
  }
  showDetails(m_rows[index]);
}

void DebugScenarioSelectPane::showDetails(Maybe<DebugScenarioListing> const& listing) {
  m_selected = listing;
  auto icon = fetchChild<ImageWidget>("detailIcon");
  auto name = fetchChild<LabelWidget>("detailName");
  auto category = fetchChild<LabelWidget>("detailCategory");
  auto text = fetchChild<LabelWidget>("detailArea.detailText");
  auto info = fetchChild<LabelWidget>("detailInfo");
  auto launchButton = fetchChild<ButtonWidget>("launch");

  icon->setImage("");
  if (!listing) {
    name->setText("");
    category->setText("");
    info->setText("");
    text->setText(m_rows.empty() ? "" : m_config.getString("noSelectionText", ""));
    launchButton->setEnabled(false);
    return;
  }

  auto const& def = listing->definition;
  if (def.isType(Json::Type::Object)) {
    name->setText(def.getString("name"));
    category->setText(strf("{} - {}", def.getString("category"), def.getString("id")));
    if (auto iconPath = def.optString("icon"))
      icon->setImage(*iconPath);
  } else {
    name->setText(AssetPath::filename(listing->path));
    category->setText(listing->path);
  }

  if (listing->error) {
    text->setText(strf("{}This scenario cannot be launched:^reset;\n{}\n\n{}", m_config.getString("invalidColor", ""), *listing->error, listing->path));
    info->setText("");
    launchButton->setEnabled(false);
    return;
  }

  text->setText(def.getString("description"));
  String world = "ship";
  if (auto w = def.opt("world")) {
    String type = w->getString("type");
    if (type == "instance")
      world = strf("instance '{}'", w->getString("name"));
    else if (type == "celestial")
      world = strf("planet {}", w->getString("coordinate"));
    else if (type == "warp")
      world = w->getString("warp");
  }
  String player = def.get("player").getString("mode", "") == "select" ? "choose a character" : "temporary player";
  info->setText(strf("{}, {}", player, world));
  launchButton->setEnabled(true);
}

void DebugScenarioSelectPane::launch() {
  if (!m_selected || m_selected->error || !m_selected->definition.isType(Json::Type::Object))
    return;
  m_launchCallback(m_selected->definition);
}

}
