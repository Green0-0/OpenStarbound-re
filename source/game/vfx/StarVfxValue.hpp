#pragma once

// Value expressions of the .vfx format (DESIGN.md 3.3): constants, random
// ranges, parameter bindings, curves and gradients over life, palette colours.
// Everything is compiled once when the definition is loaded; evaluation at run
// time is a few multiply-adds and a LUT lookup.

#include "StarArray.hpp"
#include "StarVfxTypes.hpp"
#include "StarVfxRandom.hpp"

namespace Star {

STAR_EXCEPTION(VfxException, StarException);

enum class VfxEase : uint8_t {
  Linear,
  InQuad, OutQuad, InOutQuad,
  InCubic, OutCubic, InOutCubic,
  InExpo, OutExpo,
  OutBack, OutElastic,
  Step,      // holds the left key value
  Smooth     // smoothstep
};
extern EnumMap<VfxEase> const VfxEaseNames;

float vfxEase(VfxEase ease, float t);

// ---------------------------------------------------------------------------
// Parse context: collects errors with JSON paths instead of throwing, resolves
// palette references and parameter declarations, and checks asset existence.
// The same context type is used by the database at load time, by the asset
// validator (sbtest_tool validate-assets --kinds vfx) and by unit tests (with
// callbacks that do not need Root).

enum class VfxParamType : uint8_t { Float, Int, Bool, Vec2, Color, String, Entity, Points, Json };
extern EnumMap<VfxParamType> const VfxParamTypeNames;

struct VfxParamDecl {
  String name;
  VfxParamType type = VfxParamType::Float;
  Json defaultValue;   // null = required unless a built-in default exists
  String description;
};

struct VfxIssue {
  bool error = true;  // false = warning
  String path;        // asset path + JSON pointer, e.g. "/vfx/hit/fire.vfx:/components/2/size"
  String message;
};

class VfxPalette;

class VfxParseContext {
public:
  typedef function<bool(AssetPath const&)> AssetExists;

  VfxParseContext(String assetPath, VfxPalette const* palette, AssetExists imageExists = {}, AssetExists soundExists = {});

  void error(String const& jsonPath, String const& message);
  void warn(String const& jsonPath, String const& message);
  List<VfxIssue> const& issues() const;
  bool hasErrors() const;

  String const& assetPath() const;
  VfxPalette const* palette() const;

  // Parameter declarations of the definition being compiled ("$name" lookups).
  void declareParam(VfxParamDecl decl);
  Maybe<size_t> paramIndex(String const& name) const;
  List<VfxParamDecl> const& params() const;

  // Resolves a relative image / sound path against the definition and checks
  // that it exists (warning when the callback is empty).
  AssetPath image(String const& jsonPath, String const& path);
  String sound(String const& jsonPath, String const& path);

private:
  String m_assetPath;
  VfxPalette const* m_palette;
  AssetExists m_imageExists;
  AssetExists m_soundExists;
  List<VfxIssue> m_issues;
  List<VfxParamDecl> m_params;
};

// Resolved parameter values of one instance, indexed like the definition's
// declarations (built-ins first, see DESIGN.md 3.4).
class VfxResolvedParams {
public:
  float getFloat(size_t index) const;
  Vec2F getVec2(size_t index) const;
  Vec4F getColor(size_t index) const;  // linear 0..1 (may exceed 1: HDR)
  String const& getString(size_t index) const;
  Json const& getJson(size_t index) const;

  List<Json> values;
  List<Vec4F> colors; // pre-converted colour slots
};

// ---------------------------------------------------------------------------
// Curves: piecewise keys with per-segment ease, baked into a 64 entry LUT over
// normalised time [0, 1].
//   1.5                                         constant
//   { "keys" : [[0, 0], [0.2, 1.4, "outBack"], [1, 0]] }
//   { "from" : 0, "to" : 1, "ease" : "outCubic" }

class VfxCurve {
public:
  static unsigned const LutSize = 64;

  VfxCurve();
  static VfxCurve constant(float value);
  static VfxCurve parse(Json const& json, String const& jsonPath, VfxParseContext& context);

  float sample(float t) const;
  bool isConstant() const;
  float minValue() const;
  float maxValue() const;

private:
  Array<float, LutSize> m_lut;
  bool m_constant;
};

// Colour gradient over normalised time, colours may come from palettes.
//   "#ffb347"  "@fire.core"  [255, 180, 70, 255]
//   { "keys" : [[0, "@fire.hot"], [0.3, "@fire.core"], [1, "@fire.ember", 0]] }   (third entry: alpha 0..1)
class VfxGradient {
public:
  static unsigned const LutSize = 32;

  VfxGradient();
  static VfxGradient constant(Vec4F color);
  static VfxGradient parse(Json const& json, String const& jsonPath, VfxParseContext& context);

  Vec4F sample(float t) const;  // straight RGBA, linear 0..1, rgb may exceed 1 (HDR)
  bool isConstant() const;
  // True when the gradient references "@$element..." / "$color" and must be
  // re-baked per instance (see VfxColor).
  bool dependsOnParams() const;

private:
  Array<Vec4F, LutSize> m_lut;
  bool m_constant;
  bool m_dynamic;
  Json m_source; // kept for per-instance rebaking of dynamic gradients
};

// ---------------------------------------------------------------------------
// Scalar property: spawn value * (optional) over-life curve.
//   2.0                         constant
//   { "rand" : [1, 3] }         uniform per spawned particle (or per instance for instance-level props)
//   "$scale"                    parameter
//   { "param" : "intensity", "mul" : 4, "add" : 1, "clamp" : [1, 6] }
//   { "base" : <any of the above>, "overLife" : <curve> }
//   { "base" : ..., "overParam" : { "param" : "intensity", "curve" : <curve> } }

class VfxScalar {
public:
  VfxScalar();
  static VfxScalar constant(float value);
  static VfxScalar parse(Json const& json, String const& jsonPath, VfxParseContext& context, float defaultValue = 0.0f);

  // Value chosen when a particle / instance is created.
  float spawnValue(VfxRng& rng, VfxResolvedParams const& params) const;
  // Multiplier at normalised life t (1 when there is no over-life curve).
  float lifeFactor(float t) const;
  bool hasLifeCurve() const;
  bool isConstant() const;

private:
  enum class Source : uint8_t { Constant, Random, Param };
  Source m_source;
  float m_a;
  float m_b;
  size_t m_param;
  float m_mul;
  float m_add;
  Maybe<Vec2F> m_clamp;
  Maybe<VfxCurve> m_overLife;
  Maybe<pair<size_t, VfxCurve>> m_overParam;
};

// 2D vector property, same grammar with [x, y] constants and
//   { "rand" : [[x0, y0], [x1, y1]] }   { "randDisc" : r }   "$direction"
//   { "param" : "direction", "mul" : 12, "rotate" : 0.3 }
class VfxVector {
public:
  VfxVector();
  static VfxVector constant(Vec2F value);
  static VfxVector parse(Json const& json, String const& jsonPath, VfxParseContext& context, Vec2F defaultValue = Vec2F());

  Vec2F spawnValue(VfxRng& rng, VfxResolvedParams const& params) const;
  float lifeFactor(float t) const;

private:
  enum class Source : uint8_t { Constant, Box, Disc, Param };
  Source m_source;
  Vec2F m_a;
  Vec2F m_b;
  float m_radius;
  size_t m_param;
  float m_mul;
  float m_rotate;
  Maybe<VfxCurve> m_overLife;
};

// Colour property: a gradient over life, optionally picked at random from a
// list per particle ({ "pick" : ["@ice.core", "@ice.highlight"] }), with an
// HDR "intensity" multiplier ({ "gradient" : ..., "hdr" : 1.8 }).
class VfxColor {
public:
  VfxColor();
  static VfxColor parse(Json const& json, String const& jsonPath, VfxParseContext& context);

  // Bakes param-dependent gradients for one instance (element palette, $color).
  void bind(VfxResolvedParams const& params, VfxPalette const& palette);
  // Index chosen per particle when "pick" is used.
  uint8_t pick(VfxRng& rng) const;
  Vec4F sample(uint8_t picked, float t) const;

private:
  List<VfxGradient> m_options;
  float m_hdr;
};

// ---------------------------------------------------------------------------
// Palettes (/vfx/palettes.config, DESIGN.md 1.3). Colour references:
//   "@fire.core"          fixed element
//   "@$element.core"      element taken from the instance's element param
//   "@$element.core|fire" with fallback element when the param names an unknown element

class VfxPalette {
public:
  VfxPalette();
  explicit VfxPalette(Json const& config);

  bool hasElement(String const& element) const;
  StringList elements() const;
  Maybe<Vec4F> color(String const& element, String const& slot) const;
  // Parses "@..." references; elementParam is the instance element for "@$element".
  Maybe<Vec4F> resolve(String const& reference, Maybe<String> const& elementParam = {}) const;
  // Element used for unknown / missing element params.
  String const& defaultElement() const;
  // Maps legacy elemental types / damage kinds to palette elements ("default" -> "physical").
  String elementFor(String const& elementalType) const;

private:
  StringMap<StringMap<Vec4F>> m_elements;
  StringMap<String> m_aliases;
  String m_defaultElement;
};

}
