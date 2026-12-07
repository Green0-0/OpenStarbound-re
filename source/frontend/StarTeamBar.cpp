#include "StarTeamBar.hpp"
#include "StarMainInterface.hpp"
#include "StarJsonExtra.hpp"
#include "StarRoot.hpp"
#include "StarUniverseClient.hpp"
#include "StarGuiReader.hpp"
#include "StarButtonWidget.hpp"
#include "StarTeamClient.hpp"
#include "StarImageWidget.hpp"
#include "StarProgressWidget.hpp"
#include "StarTextBoxWidget.hpp"
#include "StarLabelWidget.hpp"
#include "StarPlayer.hpp"
#include "StarAssets.hpp"
#include "StarWorldClient.hpp"
#include "StarPortraitWidget.hpp"
#include "StarMathCommon.hpp"
#include "StarPlayerLuaBindings.hpp"
#include "StarStatusControllerLuaBindings.hpp"
#include "StarCelestialLuaBindings.hpp"
#include "StarLuaGameConverters.hpp"
#include "StarStatusController.hpp"
#include "StarLogging.hpp"
#include "StarAssetPath.hpp"

namespace Star {

// cook: segmented hunger gauge -------------------------------------------------
// The food bar shows the cook queue (status property "cookQueue", oldest first) as coloured chunks with food
// icons; hovering it lists the foods and the summed buffs (status property "cookTotals"). Everything visual comes
// from /interface/cook/gauge.config. See doc/cooking-overhaul/hud.md. Absent queue or config: the plain bar.

namespace {
  Vec4B cookColor(Json const& v, Vec4B const& def) {
    try {
      if (v.isType(Json::Type::String) || v.isType(Json::Type::Array))
        return jsonToColor(v).toRgba();
    } catch (std::exception const&) {}
    return def;
  }

  Vec4B cookShade(Vec4B const& c, float f) {
    auto ch = [f](uint8_t v) { return (uint8_t)clamp<float>(std::round(v * f), 0.0f, 255.0f); };
    return Vec4B(ch(c[0]), ch(c[1]), ch(c[2]), c[3]);
  }

  String cookNumber(float v) {
    String s = strf("{:.1f}", v);
    if (s.endsWith(".0"))
      s = s.substr(0, s.size() - 2);
    return s;
  }

  // Same text rules as cookgen.describeBuff: "desc" with {v}, else "name +v", else the id.
  String cookDescribeBuff(Json const& buffs, String const& id, Json const& value) {
    Json def = buffs.isType(Json::Type::Object) ? buffs.get(id, Json()) : Json();
    String name = def.isType(Json::Type::Object) ? def.getString("name", id) : id;
    Maybe<String> desc = def.isType(Json::Type::Object) ? def.optString("desc") : Maybe<String>();
    if (!value.canConvert(Json::Type::Float))
      return desc ? desc->replace("{v}", "").trim() : name;
    float v = value.toFloat();
    String num = cookNumber(std::fabs(v));
    if (desc && desc->contains("{v}")) {
      if (v < 0 && desc->contains("+{v}"))
        return desc->replace("+{v}", "-" + num);
      return desc->replace("{v}", v < 0 ? "-" + num : num);
    }
    if (desc)
      return *desc;
    return strf("{} {}{}", name, v < 0 ? "-" : "+", num);
  }
}

class CookGaugeTooltip : public Pane {
public:
  struct Row {
    String left;
    String right;
    Maybe<Vec4B> swatch;
    Vec4B color;
    bool header = false;
    bool rule = false;
  };

  CookGaugeTooltip(Json const& config, List<Row> rows) : m_rows(std::move(rows)) {
    m_padding = jsonToVec2I(config.get("padding", JsonArray{5, 4}));
    m_lineHeight = config.getInt("lineHeight", 10);
    m_ruleHeight = config.getInt("ruleHeight", 5);
    m_swatchSize = config.getInt("swatchSize", 6);
    m_swatchGap = config.getInt("swatchGap", 3);
    m_columnGap = config.getInt("columnGap", 10);
    m_textOffset = config.getInt("textOffset", 1);
    m_background = cookColor(config.get("backgroundColor", Json()), Vec4B(0, 0, 0, 216));
    m_border = cookColor(config.get("borderColor", Json()), Vec4B(90, 90, 90, 255));
    m_ruleColor = cookColor(config.get("ruleColor", Json()), Vec4B(90, 90, 90, 255));
    m_textStyle = TextStyle(config.get("textStyle", JsonObject()));
    m_headerStyle = TextStyle(config.get("headerStyle", config.get("textStyle", JsonObject())));

    int width = config.getInt("minWidth", 100);
    int height = m_padding[1] * 2;
    for (auto const& row : m_rows) {
      if (row.rule) {
        height += m_ruleHeight;
        continue;
      }
      height += m_lineHeight;
      int w = textWidth(row.left, row.header) + textWidth(row.right, row.header);
      if (row.swatch)
        w += m_swatchSize + m_swatchGap;
      if (!row.right.empty())
        w += m_columnGap;
      width = std::max(width, w + m_padding[0] * 2);
    }
    context()->clearTextStyle();
    setSize(Vec2I(width, height));
    disableScissoring();
  }

  bool sendEvent(InputEvent const&) override { return false; }

protected:
  void renderImpl() override {
    auto ctx = context();
    RectF box = RectF(screenBoundRect());
    ctx->drawInterfaceQuad(box, m_border);
    ctx->drawInterfaceQuad(box.padded(-1), m_background);

    float left = box.xMin() + m_padding[0];
    float right = box.xMax() - m_padding[0];
    float y = box.yMax() - m_padding[1];
    for (auto const& row : m_rows) {
      if (row.rule) {
        float mid = std::floor(y - m_ruleHeight / 2.0f);
        ctx->drawInterfaceQuad(RectF(left, mid, right, mid + 1), m_ruleColor);
        y -= m_ruleHeight;
        continue;
      }
      y -= m_lineHeight;
      float x = left;
      if (row.swatch) {
        float sy = y + std::floor((m_lineHeight - m_swatchSize) / 2.0f);
        ctx->drawInterfaceQuad(RectF(x, sy, x + m_swatchSize, sy + m_swatchSize), Vec4B(0, 0, 0, 255));
        ctx->drawInterfaceQuad(RectF(x + 1, sy + 1, x + m_swatchSize - 1, sy + m_swatchSize - 1), *row.swatch);
        x += m_swatchSize + m_swatchGap;
      }
      ctx->setTextStyle(row.header ? m_headerStyle : m_textStyle);
      ctx->setFontColor(row.color);
      ctx->renderInterfaceText(row.left, TextPositioning(Vec2F(x, y + m_textOffset), HorizontalAnchor::LeftAnchor, VerticalAnchor::BottomAnchor));
      if (!row.right.empty())
        ctx->renderInterfaceText(row.right, TextPositioning(Vec2F(right, y + m_textOffset), HorizontalAnchor::RightAnchor, VerticalAnchor::BottomAnchor));
    }
    ctx->clearTextStyle();
  }

private:
  int textWidth(String const& text, bool header) {
    if (text.empty())
      return 0;
    context()->setTextStyle(header ? m_headerStyle : m_textStyle);
    return (int)std::ceil(context()->determineInterfaceTextSize(text, TextPositioning()).width());
  }

  List<Row> m_rows;
  Vec2I m_padding;
  int m_lineHeight;
  int m_ruleHeight;
  int m_swatchSize;
  int m_swatchGap;
  int m_columnGap;
  int m_textOffset;
  Vec4B m_background;
  Vec4B m_border;
  Vec4B m_ruleColor;
  TextStyle m_textStyle;
  TextStyle m_headerStyle;
};

// A Hud-layer pane exactly over the food bar: the team bar pane itself has no size, so it cannot be hovered.
// It draws the gauge and supplies the tooltip; it never consumes input.
class CookGaugePane : public Pane {
public:
  CookGaugePane(Json config) : m_config(std::move(config)) {
    m_rectAdjust = jsonToRectI(m_config.get("rectAdjust", JsonArray{0, 0, 0, 0}));
    m_insets = jsonToRectI(m_config.get("insets", JsonArray{0, 1, 0, 0}));
    m_background = m_config.getString("background", "");
    m_borderColor = cookColor(m_config.get("borderColor", Json()), Vec4B(0, 0, 0, 255));
    m_emptyColor = cookColor(m_config.get("emptyColor", Json()), Vec4B(28, 28, 32, 255));
    m_plainColor = cookColor(m_config.get("plainColor", Json()), Vec4B(150, 150, 150, 255));
    m_separatorColor = cookColor(m_config.get("separatorColor", Json()), Vec4B(0, 0, 0, 255));
    m_separatorWidth = m_config.getInt("separatorWidth", 1);
    m_separatorAtEnd = m_config.getBool("separatorAtEnd", true);
    m_flashColor = cookColor(m_config.get("lowFoodFlashColor", Json()), Vec4B(255, 255, 255, 95));
    for (auto const& f : m_config.getArray("shade", JsonArray{1.0f}))
      m_shade.append(f.toFloat());
    if (m_shade.empty())
      m_shade.append(1.0f);

    Json icon = m_config.get("icon", JsonObject());
    m_iconMinChunkWidth = icon.getInt("minChunkWidth", 10);
    m_iconMaxSize = jsonToVec2F(icon.get("maxSize", JsonArray{8, 8}));
    m_iconPadding = icon.getFloat("padding", 1);
    m_iconOffset = jsonToVec2F(icon.get("offset", JsonArray{0, 0}));
    m_iconIntegerScale = icon.getBool("integerScale", true);
    m_iconShadowColor = cookColor(icon.get("shadowColor", Json()), Vec4B(0, 0, 0, 0));
    m_iconShadowOffset = jsonToVec2F(icon.get("shadowOffset", JsonArray{1, -1}));

    m_maxFood = 1;
    m_flash = false;
    setAnchor(PaneAnchor::None);
    disableScissoring();
  }

  Json const& config() const { return m_config; }

  // rect: the food bar in interface coordinates
  void setGauge(RectI const& rect, float maxFood, Json const& queue, Json const& totals, bool flash) {
    RectI r(rect.xMin() - m_rectAdjust.xMin(), rect.yMin() - m_rectAdjust.yMin(),
        rect.xMax() + m_rectAdjust.xMax(), rect.yMax() + m_rectAdjust.yMax());
    setPosition(r.min());
    setSize(r.size());
    m_maxFood = maxFood;
    m_totals = totals;
    m_flash = flash;
    if (queue != m_queue) {
      m_queue = queue;
      parseQueue();
    }
  }

  bool sendEvent(InputEvent const&) override { return false; }

  PanePtr createTooltip(Vec2I const&) override {
    Json tip = m_config.get("tooltip", JsonObject());
    auto assets = Root::singleton().assets();
    Vec4B textColor = cookColor(tip.get("textColor", Json()), Vec4B(255, 255, 255, 255));
    Vec4B headerColor = cookColor(tip.get("headerColor", Json()), Vec4B(255, 210, 90, 255));
    Vec4B dimColor = cookColor(tip.get("dimColor", Json()), Vec4B(160, 160, 160, 255));
    Vec4B positiveColor = cookColor(tip.get("positiveColor", Json()), Vec4B(150, 230, 120, 255));
    Vec4B negativeColor = cookColor(tip.get("negativeColor", Json()), Vec4B(240, 110, 100, 255));

    List<CookGaugeTooltip::Row> rows;
    auto addRow = [&](String left, String right, Vec4B color, bool header = false, Maybe<Vec4B> swatch = {}) {
      CookGaugeTooltip::Row row;
      row.left = std::move(left);
      row.right = std::move(right);
      row.color = color;
      row.header = header;
      row.swatch = swatch;
      rows.append(std::move(row));
    };
    auto addRule = [&]() {
      CookGaugeTooltip::Row row;
      row.rule = true;
      rows.append(std::move(row));
    };

    float total = 0;
    for (auto const& e : m_entries)
      total += e.amount;
    addRow(tip.getString("title", "Food"), strf("{}%", cookNumber(std::round(total / m_maxFood * 100.0f))), headerColor, true);
    for (auto const& e : m_entries)
      addRow(e.name, strf("{}%", cookNumber(std::round(e.amount / m_maxFood * 1000.0f) / 10.0f)), textColor, false, e.color);

    addRule();
    addRow(tip.getString("buffsTitle", "Buffs"), "", headerColor, true);

    Json buffs;
    String buffsPath = tip.getString("buffsConfig", "/cook/buffs.config");
    try {
      if (assets->assetExists(buffsPath))
        buffs = assets->json(buffsPath).get("buffs", Json());
    } catch (std::exception const& e) {
      Logger::warn("cook: gauge tooltip cannot read {}: {}", buffsPath, outputException(e, false));
    }

    float minShown = tip.getFloat("minShownValue", 0.05f);
    size_t maxBuffRows = tip.getUInt("maxBuffRows", 24);
    List<pair<String, Json>> totals;
    if (m_totals.isType(Json::Type::Object)) {
      for (auto const& p : m_totals.iterateObject()) {
        if (p.second.canConvert(Json::Type::Float) && std::fabs(p.second.toFloat()) < minShown)
          continue;
        if (p.second.isNull() || (p.second.isType(Json::Type::Bool) && !p.second.toBool()))
          continue;
        totals.append(p);
      }
    }
    sort(totals, [](pair<String, Json> const& a, pair<String, Json> const& b) { return a.first < b.first; });
    if (totals.empty())
      addRow(tip.getString("noBuffsText", "No food buffs"), "", dimColor);
    for (size_t i = 0; i < totals.size() && i < maxBuffRows; ++i) {
      auto const& p = totals[i];
      bool negative = p.second.canConvert(Json::Type::Float) && p.second.toFloat() < 0;
      addRow(cookDescribeBuff(buffs, p.first, p.second), "", negative ? negativeColor : positiveColor);
    }
    if (totals.size() > maxBuffRows)
      addRow(tip.getString("moreText", "+{n} more").replace("{n}", toString(totals.size() - maxBuffRows)), "", dimColor);

    return make_shared<CookGaugeTooltip>(tip, std::move(rows));
  }

protected:
  void renderImpl() override {
    auto ctx = context();
    float scale = ctx->interfaceScale();
    auto sp = [scale](int v) { return std::round(v * scale); };
    auto quad = [&](int x0, int y0, int x1, int y1, Vec4B const& color) {
      if (x1 > x0 && y1 > y0)
        ctx->drawQuad(RectF(sp(x0), sp(y0), sp(x1), sp(y1)), color);
    };

    RectI rect = screenBoundRect();
    RectI fill(rect.xMin() + m_insets.xMin(), rect.yMin() + m_insets.yMin(),
        rect.xMax() - m_insets.xMax(), rect.yMax() - m_insets.yMax());
    // rows of the fill area from the top, each with its own shade (the vanilla bar is lit from above)
    auto fillColumns = [&](int x0, int x1, Vec4B const& color) {
      for (int y = fill.yMax() - 1, row = 0; y >= fill.yMin(); --y, ++row)
        quad(x0, y, x1, y + 1, cookShade(color, m_shade[std::min<size_t>(row, m_shade.size() - 1)]));
    };

    if (!m_background.empty()) {
      ctx->drawInterfaceQuad(m_background, RectF(Vec2F(), Vec2F(ctx->textureSize(m_background))), RectF(rect));
    } else {
      quad(rect.xMin(), rect.yMin(), rect.xMax(), rect.yMax(), m_borderColor);
      fillColumns(fill.xMin(), fill.xMax(), m_emptyColor);
    }

    int width = fill.width();
    float cumulative = 0;
    m_chunks.clear();
    for (size_t i = 0; i < m_entries.size(); ++i) {
      auto const& e = m_entries[i];
      int x0 = fill.xMin() + (int)std::round(width * std::min(cumulative / m_maxFood, 1.0f));
      cumulative += e.amount;
      int x1 = fill.xMin() + (int)std::round(width * std::min(cumulative / m_maxFood, 1.0f));
      if (x1 <= x0)
        continue;
      fillColumns(x0, x1, e.color);
      m_chunks.append({x0, x1, i});
    }
    for (size_t c = 0; c < m_chunks.size(); ++c) {
      auto const& chunk = m_chunks[c];
      bool last = c + 1 == m_chunks.size();
      if (last && !(m_separatorAtEnd && chunk.x1 < fill.xMax()))
        continue;
      if (chunk.x1 - chunk.x0 > m_separatorWidth)
        quad(chunk.x1 - m_separatorWidth, fill.yMin(), chunk.x1, fill.yMax(), m_separatorColor);
    }

    if (m_flash)
      quad(rect.xMin(), rect.yMin(), rect.xMax(), rect.yMax(), m_flashColor);

    // icons: whole texels per screen pixel when they are scaled up, so they stay crisp at any interface scale
    for (auto const& chunk : m_chunks) {
      auto const& e = m_entries[chunk.entry];
      if (!e.icon || chunk.x1 - chunk.x0 < m_iconMinChunkWidth)
        continue;
      auto texSize = iconSize(*e.icon);
      if (!texSize)
        continue;
      float boxW = std::min(m_iconMaxSize[0], chunk.x1 - chunk.x0 - 2 * m_iconPadding);
      float boxH = m_iconMaxSize[1];
      if (boxW <= 0 || boxH <= 0)
        continue;
      float ratio = std::min(boxW / (*texSize)[0], boxH / (*texSize)[1]) * scale;
      if (m_iconIntegerScale && ratio >= 1)
        ratio = std::floor(ratio);
      Vec2F drawSize = *texSize * ratio;
      Vec2F center((sp(chunk.x0) + sp(chunk.x1)) / 2, (sp(fill.yMin()) + sp(fill.yMax())) / 2);
      center += m_iconOffset * scale;
      Vec2F pos = (center - drawSize / 2).round();
      if (m_iconShadowColor[3] > 0)
        ctx->drawQuad(*e.icon, pos + (m_iconShadowOffset * scale).round(), ratio, m_iconShadowColor);
      ctx->drawQuad(*e.icon, pos, ratio);
    }
  }

private:
  struct Entry {
    float amount;
    Vec4B color;
    Maybe<AssetPath> icon;
    String name;
  };
  struct Chunk {
    int x0;
    int x1;
    size_t entry;
  };

  void parseQueue() {
    m_entries.clear();
    if (!m_queue.isType(Json::Type::Array))
      return;
    String plainName = m_config.get("tooltip", JsonObject()).getString("plainName", "Plain food");
    for (auto const& e : m_queue.iterateArray()) {
      if (!e.isType(Json::Type::Object))
        continue;
      Entry entry;
      entry.amount = e.get("amount", 0).canConvert(Json::Type::Float) ? e.get("amount", 0).toFloat() : 0.0f;
      if (!(entry.amount > 0))
        continue;
      entry.color = cookColor(e.get("color", Json()), m_plainColor);
      entry.name = e.optString("name").value(plainName);
      if (auto icon = e.optString("icon")) {
        if (!icon->empty()) {
          try {
            // cook: skip icons whose image is missing (e.g. FU-only art without FU) instead of failing every frame
            auto path = AssetPath::split(*icon + e.optString("directives").value(""));
            if (Root::singleton().assets()->assetExists(path.basePath))
              entry.icon = path;
          } catch (std::exception const&) {}
        }
      }
      m_entries.append(std::move(entry));
    }
  }

  Maybe<Vec2F> iconSize(AssetPath const& icon) {
    String key = AssetPath::join(icon);
    if (auto cached = m_iconSizes.ptr(key))
      return *cached;
    Maybe<Vec2F> size;
    try {
      if (Root::singleton().assets()->assetExists(icon.basePath)) {
        Vec2U s = context()->textureSize(icon);
        if (s[0] > 0 && s[1] > 0)
          size = Vec2F(s);
      }
    } catch (std::exception const& e) {
      Logger::warn("cook: gauge icon '{}' failed: {}", key, outputException(e, false));
    }
    if (m_iconSizes.size() > 256)
      m_iconSizes.clear();
    m_iconSizes[key] = size;
    return size;
  }

  Json m_config;
  RectI m_rectAdjust;
  RectI m_insets;
  String m_background;
  Vec4B m_borderColor;
  Vec4B m_emptyColor;
  Vec4B m_plainColor;
  Vec4B m_separatorColor;
  int m_separatorWidth;
  bool m_separatorAtEnd;
  Vec4B m_flashColor;
  List<float> m_shade;
  int m_iconMinChunkWidth;
  Vec2F m_iconMaxSize;
  float m_iconPadding;
  Vec2F m_iconOffset;
  bool m_iconIntegerScale;
  Vec4B m_iconShadowColor;
  Vec2F m_iconShadowOffset;

  float m_maxFood;
  bool m_flash;
  Json m_queue;
  Json m_totals;
  List<Entry> m_entries;
  List<Chunk> m_chunks;
  StringMap<Maybe<Vec2F>> m_iconSizes;
};

static void addGameCallbacks(LuaBaseComponent& script, UniverseClientPtr const& client) {
  script.setLuaRoot(client->luaRoot());
  script.addCallbacks("player", LuaBindings::makePlayerCallbacks(client->mainPlayer().get()));
  script.addCallbacks("status", LuaBindings::makeStatusControllerCallbacks(client->mainPlayer()->statusController()));
  script.addCallbacks("celestial", LuaBindings::makeCelestialCallbacks(client.get()));
}

TeamBar::TeamBar(MainInterface* mainInterface, UniverseClientPtr client)
  : BaseScriptPane(BaseScriptPane::windowConfig("/interface/windowconfig/teambar.config", false), false) {
  m_mainInterface = mainInterface;
  m_client = client;
  addGameCallbacks(m_script, m_client);

  m_guiContext = GuiContext::singletonPtr();
  auto assets = Root::singleton().assets();

  m_teamInvite = make_shared<TeamInvite>(this);
  m_teamInvitation = make_shared<TeamInvitation>(this);
  m_teamMemberMenu = make_shared<TeamMemberMenu>(this);

  m_nameStyle = assets->json("/interface.config:teamBarNameStyle");
  m_nameStyle.fontSize = assets->json("/interface.config:font.nameSize").toInt();
  m_nameOffset = jsonToVec2F(assets->json("/interface.config:nameOffset"));

  m_reader->registerCallback("inviteButton", [this](Widget*) { inviteButton(); });
  m_reader->registerCallback("showSelfMenu", [this](Widget*) {
      if (!m_client->teamClient()->isMemberOfTeam())
        return;
      auto position = jsonToVec2I(Root::singleton().assets()->json("/interface/windowconfig/teambar.config:selfMenuOffset"));
      position[1] += windowHeight() / m_guiContext->interfaceScale();
      showMemberMenu(m_client->mainPlayer()->clientContext()->clientUuid(), position);
    });

  construct(m_config.get("gui"));

  m_healthBar = fetchChild<ProgressWidget>("healthBar");
  m_energyBar = fetchChild<ProgressWidget>("energyBar");
  m_foodBar = fetchChild<ProgressWidget>("foodBar");
  m_nameLabel = fetchChild<LabelWidget>("name");

  m_energyBarColor = jsonToColor(assets->json("/interface/windowconfig/teambar.config:energyBarColor"));
  m_energyBarRegenMixColor = jsonToColor(assets->json("/interface/windowconfig/teambar.config:energyBarRegenMixColor"));
  m_energyBarUnusableColor = jsonToColor(assets->json("/interface/windowconfig/teambar.config:energyBarUnusableColor"));

  m_energyBar->setColor(m_energyBarColor);

  m_portrait = fetchChild<PortraitWidget>("portrait");
  m_portrait->setEntity(as<PortraitEntity>(m_client->mainPlayer()));

  // "teamBar" script callbacks: the identity portrait can show another entity (defaults to the player) or another mode
  LuaCallbacks teamBarCallbacks;
  teamBarCallbacks.registerCallback("setPortraitEntity", [this](Maybe<EntityId> entityId) {
      PortraitEntityPtr entity;
      if (!entityId)
        entity = as<PortraitEntity>(m_client->mainPlayer());
      else if (auto world = m_client->worldClient())
        entity = as<PortraitEntity>(world->entity(*entityId));
      m_portrait->setEntity(entity);
    });
  teamBarCallbacks.registerCallback("setPortraitMode", [this](String const& mode) {
      m_portrait->setMode(PortraitModeNames.getLeft(mode));
    });
  teamBarCallbacks.registerCallback("setPortraitScale", [this](float scale) {
      m_portrait->setScale(scale);
    });
  m_script.addCallbacks("teamBar", std::move(teamBarCallbacks));

  // cook: segmented gauge, only when the cook assets provide its config
  String gaugeConfigPath = "/interface/cook/gauge.config";
  if (assets->assetExists(gaugeConfigPath)) {
    try {
      Json gaugeConfig = assets->json(gaugeConfigPath);
      if (gaugeConfig.getBool("enabled", true))
        m_cookGauge = make_shared<CookGaugePane>(gaugeConfig);
    } catch (std::exception const& e) {
      Logger::error("cook: cannot load {}: {}", gaugeConfigPath, outputException(e, false));
    }
  }

  updatePlayerResources();
  disableScissoring();
}

bool TeamBar::sendEvent(InputEvent const& event) {
  if (event.is<MouseButtonDownEvent>()
      && (event.get<MouseButtonDownEvent>().mouseButton == MouseButton::Left || event.get<MouseButtonDownEvent>().mouseButton == MouseButton::Right)) {
    if (m_teamMemberMenu->isDisplayed() && !m_teamMemberMenu->inMember(*context()->mousePosition(event)))
      m_teamMemberMenu->dismiss();
  }
  return Pane::sendEvent(event);
}

void TeamBar::invitePlayer(String const& playerName) {
  m_client->teamClient()->invitePlayer(playerName);
}

void TeamBar::acceptInvitation(Uuid const& inviterUuid) {
  m_client->teamClient()->acceptInvitation(inviterUuid);
}

// cook: the gauge pane is displayed and dismissed together with the team bar, never from update(): the pane
// manager is iterating the Hud layer while it updates panes.
void TeamBar::displayed() {
  BaseScriptPane::displayed();
  if (m_cookGauge && !m_mainInterface->paneManager()->isDisplayed(m_cookGauge)) {
    m_mainInterface->paneManager()->displayPane(PaneLayer::Hud, m_cookGauge);
    m_cookGauge->hide();
  }
}

void TeamBar::dismissed() {
  BaseScriptPane::dismissed();
  if (m_cookGauge && m_mainInterface->paneManager()->isDisplayed(m_cookGauge))
    m_mainInterface->paneManager()->dismissPane(m_cookGauge);
}

void TeamBar::update(float dt) {
  Pane::update(dt);

  updatePlayerResources();

  auto teamClient = m_client->teamClient();

  if (!m_teamInvitation->active()) {
    if (teamClient->hasInvitationPending()) {
      auto invitation = teamClient->pullInvitation();
      m_teamInvitation->open(invitation.first, invitation.second);
      if (!m_teamInvitation->isDisplayed())
        m_mainInterface->paneManager()->displayPane(PaneLayer::Window, m_teamInvitation);
    }
  }

  if (teamClient->currentTeam() && !teamClient->isTeamLeader())
    m_teamInvite->dismiss();

  fetchChild<ImageWidget>("leader")->setVisibility(teamClient->isTeamLeader());

  buildTeamBar();

  BaseScriptPane::tick(dt);
}

void TeamBar::tick(float dt) {
  // the script is updated from update(), after the native update, so that what it sets wins
  Pane::tick(dt);
}

void TeamBar::updatePlayerResources() {
  auto player = m_client->mainPlayer();

  m_healthBar->setCurrentProgressLevel(player->healthPercentage());
  m_energyBar->setCurrentProgressLevel(player->energyPercentage());

  if (player->modeConfig().hunger) {
    m_foodBar->setCurrentProgressLevel(player->foodPercentage());
    auto assets = Root::singleton().assets();
    bool flash = false;
    if (player->foodPercentage() <= assets->json("/player.config:foodLowThreshold").toFloat()) {
      float flashTime = assets->json("/interface/windowconfig/teambar.config:foodBarFlashTime").toFloat();
      flash = fmod(Time::monotonicTime(), flashTime * 2) < flashTime;
    }
    if (flash)
      m_foodBar->setOverlay(assets->json("/interface/windowconfig/teambar.config:foodBarFlashOverlay").toString());
    else
      m_foodBar->setOverlay("");
    // cook: the gauge pane replaces the bar while the player has a food queue
    m_foodBar->setVisibility(!updateCookGauge(player, flash));
  } else {
    m_foodBar->hide();
    if (m_cookGauge)
      m_cookGauge->hide();
  }

  if (player->energyLocked()) {
    m_energyBar->setColor(m_energyBarUnusableColor);
  } else {
    m_energyBar->setColor(m_energyBarColor.mix(m_energyBarRegenMixColor, player->energyRegenBlockPercent()));
  }

  m_nameLabel->setText(player->name());
}

bool TeamBar::updateCookGauge(PlayerPtr const& player, bool flash) {
  if (!m_cookGauge)
    return false;

  auto status = player->statusController();
  Json queue = status->statusProperty("cookQueue");
  float maxFood = status->resourceMax("food").value(0.0f);
  if (!m_mainInterface->paneManager()->isDisplayed(m_cookGauge) || m_cookGauge->isDismissed()
      || !queue.isType(Json::Type::Array) || queue.size() == 0 || !(maxFood > 0)) {
    m_cookGauge->hide();
    return false;
  }

  // cook: queue.lua rewrites cookQueue at most every 5 s while amounts only drift (network budget), so the
  // per-entry amounts can be stale. The food resource is current: trim the excess from the oldest entries,
  // exactly as the queue script does on its next reconcile (doc/cooking-overhaul/runtime.md, Queue).
  float food = status->resource("food");
  float sum = 0.0f;
  for (auto const& e : queue.iterateArray())
    if (e.isType(Json::Type::Object) && e.get("amount", 0).canConvert(Json::Type::Float))
      sum += max(0.0f, e.get("amount", 0).toFloat());
  float excess = sum - food;
  if (excess > 0.0f) {
    JsonArray trimmed;
    for (auto const& e : queue.iterateArray()) {
      if (!e.isType(Json::Type::Object) || !e.get("amount", 0).canConvert(Json::Type::Float)) {
        trimmed.append(e);
        continue;
      }
      float amount = max(0.0f, e.get("amount", 0).toFloat());
      float take = min(amount, excess);
      excess -= take;
      if (amount - take > 0.0f)
        trimmed.append(e.set("amount", amount - take));
    }
    queue = Json(std::move(trimmed));
    if (queue.size() == 0) {
      m_cookGauge->hide();
      return false;
    }
  }

  m_cookGauge->setGauge(m_foodBar->screenBoundRect(), maxFood, queue, status->statusProperty("cookTotals"), flash);
  m_cookGauge->show();
  return true;
}

void TeamBar::inviteButton() {
  if (!m_teamInvite->isDisplayed())
    m_mainInterface->paneManager()->displayPane(PaneLayer::Window, m_teamInvite);
}

void TeamBar::buildTeamBar() {
  auto teamClient = m_client->teamClient();
  auto player = m_client->mainPlayer();

  auto list = fetchChild("list");
  auto assets = Root::singleton().assets();

  Vec2I offset;
  size_t controlIndex = 0;

  float portraitScale = assets->json("/interface/windowconfig/teambar.config:memberPortraitScale").toFloat();
  int memberSize = assets->json("/interface/windowconfig/teambar.config:memberSize").toInt();
  int memberSpacing = assets->json("/interface/windowconfig/teambar.config:memberSpacing").toInt();

  Uuid myUuid = player->clientContext()->clientUuid();
  for (auto member : teamClient->members()) {
    if (member.uuid == myUuid) {
      continue;
    }

    String cellName = toString(controlIndex);
    WidgetPtr cell = list->fetchChild(cellName);

    if (!cell) {
      GuiReader reader;
      cell = make_shared<Widget>();
      cell->disableScissoring();
      cell->markAsContainer();

      reader.registerCallback("showMemberMenu", [this](Widget* widget) {
          auto position = widget->screenPosition() + jsonToVec2I(Root::singleton().assets()->json("/interface/windowconfig/teambar.config:memberMenuOffset"));
          showMemberMenu(Uuid(widget->parent()->data().toString()), position);
        });

      reader.construct(assets->json("/interface/windowconfig/teambar.config:entry"), cell.get());

      list->addChild(cellName, cell);
    }

    offset[1] -= memberSize;
    cell->setPosition(offset);

    cell->setData(member.uuid.hex());

    cell->show();

    if (!teamClient->isTeamLeader(member.uuid))
      cell->fetchChild<ImageWidget>("leader")->hide();
    else
      cell->fetchChild<ImageWidget>("leader")->show();

    List<Drawable> drawables = member.portrait;
    Drawable::scaleAll(drawables, portraitScale);
    cell->fetchChild<ImageWidget>("portrait")->setDrawables(std::move(drawables));

    if (member.world == m_client->playerWorld() && m_client->worldClient()) {
      auto mpos = member.position;
      if (auto entity = m_client->worldClient()->entity(member.entity))
        mpos = entity->position();
      auto direction = m_client->worldClient()->geometry().diff(mpos, player->position());

      auto compassImage = cell->fetchChild<ImageWidget>("compass");
      compassImage->setRotation(direction.angle() - Constants::pi / 2.0f);
      compassImage->show();
      cell->fetchChild<ImageWidget>("compassoffworld")->hide();
    } else {
      cell->fetchChild<ImageWidget>("compass")->hide();
      cell->fetchChild<ImageWidget>("compassoffworld")->show();
    }

    cell->fetchChild<ProgressWidget>("healthBar")->setCurrentProgressLevel(member.healthPercentage);
    cell->fetchChild<ProgressWidget>("energyBar")->setCurrentProgressLevel(member.energyPercentage);

    offset[1] -= memberSpacing;
    controlIndex++;
  }

  auto inviteButton = fetchChild<ButtonWidget>("inviteButton");
  auto noInviteImage = fetchChild<ImageWidget>("noInviteImage");

  Vec2I inviteOffset = list->position() + offset;
  inviteButton->setPosition(inviteOffset - Vec2I{0, inviteButton->size()[1]});
  noInviteImage->setPosition(inviteOffset - Vec2I{0, noInviteImage->size()[1]});

  bool couldInvite = (!teamClient->currentTeam() || teamClient->isTeamLeader())
      && m_client->teamClient()->members().size() < Root::singleton().configuration()->get("maxTeamSize").toUInt();
  inviteButton->setVisibility(couldInvite);
  inviteButton->setEnabled(!m_teamInvitation->active());
  noInviteImage->setVisibility(!couldInvite);

  while (true) {
    String cellName = toString(controlIndex);
    WidgetPtr cell = list->fetchChild(cellName);
    if (!cell)
      break;
    cell->hide();
    controlIndex++;
  }
}

void TeamBar::showMemberMenu(Uuid memberUuid, Vec2I position) {
  m_teamMemberMenu->open(memberUuid, position);
  if (!m_teamMemberMenu->isDisplayed())
    m_mainInterface->paneManager()->displayPane(PaneLayer::Window, m_teamMemberMenu);
}

TeamInvite::TeamInvite(TeamBar* owner)
  : BaseScriptPane(BaseScriptPane::windowConfig("/interface/windowconfig/teaminvite.config"), false) {
  m_owner = owner;
  addGameCallbacks(m_script, m_owner->m_client);

  m_reader->registerCallback("ok", [this](Widget*) { ok(); });
  m_reader->registerCallback("close", [this](Widget*) { close(); });
  m_reader->registerCallback("name", [](Widget*) {});
  construct(m_config.get("gui"));
  dismiss();
}

void TeamInvite::show() {
  Pane::show();
  fetchChild<TextBoxWidget>("name")->setText("", false);
  fetchChild<TextBoxWidget>("name")->focus();
}

void TeamInvite::ok() {
  String name = fetchChild<TextBoxWidget>("name")->getText();

  // a script may change the name that is invited or return false to stop the invitation
  if (auto result = m_script.invoke<Json>("invite", name)) {
    if (result->type() == Json::Type::Bool && !result->toBool())
      return;
    if (result->type() == Json::Type::String)
      name = result->toString();
  }

  m_owner->invitePlayer(name);
  dismiss();
}

void TeamInvite::close() {
  dismiss();
}

TeamInvitation::TeamInvitation(TeamBar* owner)
  : BaseScriptPane(BaseScriptPane::windowConfig("/interface/windowconfig/teaminvitation.config"), false) {
  m_owner = owner;
  addGameCallbacks(m_script, m_owner->m_client);

  m_reader->registerCallback("ok", [this](Widget*) { ok(); });
  m_reader->registerCallback("close", [this](Widget*) { close(); });

  construct(m_config.get("gui"));
  dismiss();
}

void TeamInvitation::open(Uuid const& inviterUuid, String const& inviterName) {
  if (active())
    return;
  m_inviterUuid = inviterUuid;
  m_inviterName = inviterName;
  fetchChild<LabelWidget>("inviterName")->setText(inviterName);
  Pane::show();
}

void TeamInvitation::displayed() {
  BaseScriptPane::displayed();
  m_script.invoke("invited", m_inviterName, m_inviterUuid.hex());
}

void TeamInvitation::ok() {
  m_owner->acceptInvitation(m_inviterUuid);
  dismiss();
}

void TeamInvitation::close() {
  dismiss();
}

TeamMemberMenu::TeamMemberMenu(TeamBar* owner)
  : BaseScriptPane(BaseScriptPane::windowConfig("/interface/windowconfig/teammembermenu.config"), false) {
  m_owner = owner;
  addGameCallbacks(m_script, m_owner->m_client);

  m_reader->registerCallback("beamToShip", [this](Widget*) { beamToShip(); });
  m_reader->registerCallback("close", [this](Widget*) { close(); });
  m_reader->registerCallback("makeLeader", [this](Widget*) { makeLeader(); });
  m_reader->registerCallback("removeFromTeam", [this](Widget*) { removeFromTeam(); });
  construct(m_config.get("gui"));
}

void TeamMemberMenu::open(Uuid memberUuid, Vec2I position) {
  if (active())
    return;

  auto assets = Root::singleton().assets();

  setPosition(position);

  m_memberUuid = memberUuid;
  auto members = m_owner->m_client->teamClient()->members();
  for (auto member : members) {
    if (member.uuid == m_memberUuid) {
      m_memberName = member.name;
      fetchChild<LabelWidget>("name")->setText(member.name);
      break;
    }
  }

  updateWidgets();

  Pane::show();
}

void TeamMemberMenu::update(float dt) {
  auto stillValid = false;
  auto members = m_owner->m_client->teamClient()->members();
  for (auto member : members) {
    if (member.uuid == m_memberUuid) {
      stillValid = true;
      m_canBeam = member.warpMode != WarpMode::None && m_owner->m_client->canBeamToTeamShip();
    }
  }

  if (!stillValid) {
    close();
    return;
  }

  updateWidgets();

  Pane::update(dt);

  BaseScriptPane::tick(dt);
}

void TeamMemberMenu::tick(float dt) {
  // the script is updated from update(), after the native update
  Pane::tick(dt);
}

void TeamMemberMenu::displayed() {
  BaseScriptPane::displayed();
  m_script.invoke("opened", m_memberUuid.hex(), m_memberName);
}

void TeamMemberMenu::updateWidgets() {
  bool isLeader = m_owner->m_client->teamClient()->isTeamLeader();
  bool isSelf = m_owner->m_client->mainPlayer()->clientContext()->clientUuid() == m_memberUuid;

  fetchChild<ButtonWidget>("beamToShip")->setEnabled(m_canBeam);
  fetchChild<ButtonWidget>("makeLeader")->setEnabled(isLeader && !isSelf);
  fetchChild<ButtonWidget>("removeFromTeam")->setEnabled(isLeader || isSelf);

  auto assets = Root::singleton().assets();
  if (isSelf)
    fetchChild<ButtonWidget>("removeFromTeam")->setText(assets->json("/interface/windowconfig/teammembermenu.config:removeSelfText").toString());
  else
    fetchChild<ButtonWidget>("removeFromTeam")->setText(assets->json("/interface/windowconfig/teammembermenu.config:removeOtherText").toString());
}

void TeamMemberMenu::beamToShip() {
  if (m_canBeam)
    m_owner->m_mainInterface->warpTo(WarpToWorld{ClientShipWorldId(m_memberUuid), {}});
  dismiss();
}

void TeamMemberMenu::close() {
  dismiss();
}

void TeamMemberMenu::makeLeader() {
  m_owner->m_client->teamClient()->makeLeader(m_memberUuid);
  dismiss();
}

void TeamMemberMenu::removeFromTeam() {
  m_owner->m_client->teamClient()->removeFromTeam(m_memberUuid);
  dismiss();
}

}
