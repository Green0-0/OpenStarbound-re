#pragma once

// Compiled form of a .vfx asset (schema: doc/vfx/DESIGN.md section 3). The JSON
// is parsed and validated once by VfxDefinition::compile; the runtime only ever
// sees these structs. Field names mirror the JSON keys 1:1 (camelCase) so the
// schema in the design doc is the reference for both.

#include "StarVfxValue.hpp"
#include "StarVariant.hpp"

namespace Star {

STAR_CLASS(VfxDefinition);

enum class VfxComponentKind : uint8_t {
  Particles,   // emitter + particle simulation
  Sprite,      // one (animated) image, e.g. impact flash, weapon silhouette glow
  Ribbon,      // trail following a point source
  Beam,        // line / lightning between two points, jitter + branching
  Ring,        // expanding ring / shockwave (procedural annulus)
  Arc,         // procedural slash crescent (melee swooshes)
  Mesh,        // arbitrary polygon
  Decal,       // ground scorch / frost projected onto foreground tiles
  Light,       // light source fed into the world light map
  Camera,      // shake / kick / screen flash (local player only)
  Sound,       // one-shot or loop audio
  Number,      // sprite-font number (damage numbers)
  EntityFlash, // tint / shake of an entity's drawables (hit reaction)
  SubEffect    // spawns another definition
};
extern EnumMap<VfxComponentKind> const VfxComponentKindNames;

// "if" condition of a component (evaluated once at instance start).
struct VfxCondition {
  enum class Op : uint8_t { Always, Truthy, Equal, NotEqual, Less, GreaterEqual, In };
  Op op = Op::Always;
  size_t param = 0;
  Json value;
  bool evaluate(VfxResolvedParams const& params) const;
};

// Sprite source: a single image, a frame range of a .frames sheet, or an
// image picked per particle from a list. Flipbook playback modes:
//   "fps"      : frames per second, loop or once
//   "overLife" : frame = floor(t * count)
//   "segments" : [{ "frames" : [0, 5], "time" : 0.12, "ease" : "outCubic" },
//                 { "hold" : true },
//                 { "frames" : [6, 7], "time" : 0.1 }]   tail segments are anchored to the end of life
// Size buckets ("sizes" : { "8" : "glow8.png", "16" : "glow16.png", ... }) pick
// the image whose nominal pixel size is closest to the drawn size, so soft
// gradients keep ~1 texel per world pixel (DESIGN.md 1.2).
struct VfxImageDef {
  enum class Playback : uint8_t { Static, Fps, OverLife, Segments, Random };
  struct Segment {
    int firstFrame = 0;
    int lastFrame = 0;
    float time = 0.0f;   // 0 = hold
    VfxEase ease = VfxEase::Linear;
    bool anchoredToEnd = false;
  };

  List<VfxTextureId> frames;                    // interned paths, in playback order
  List<pair<float, List<VfxTextureId>>> sizeBuckets; // nominal size in world pixels -> frames
  Playback playback = Playback::Static;
  float fps = 12.0f;
  bool loop = true;
  List<Segment> segments;
  Vec2F pivot = Vec2F(0.5f, 0.5f);              // normalised image pivot
  bool usesParamImage = false;                  // "image" : "$image" (weapon silhouettes)
  String directives;                            // appended to every frame ("?fade=ffffff=1")
};

struct VfxRenderDef {
  EntityRenderLayer layer = 0;  // parsed from "layer" : "Player+1" etc. (0 = definition default)
  // "Entity-1" / "Entity" / "Entity+1": relative to the attached entity's own
  // layer (VfxAnchor::renderLayer), resolved when the instance starts.
  Maybe<int> entityRelativeLayer;
  VfxBlend blend = VfxBlend::Alpha;
  VfxScalar additive;           // 0..1 blend between alpha and additive (Additive blend = 1)
  VfxScalar emissive;           // 0..1 bloom drive (HDR boost)
  bool lit = false;             // multiplied by the light map (default fullbright)
  bool snap = true;             // world-pixel snapping of vertices
  int rotationSteps = 0;        // quantise sprite rotation (0 = free; 16 typical for pixel art)
  float distortionStrength = 0; // Distortion blend: max offset in world pixels
};

struct VfxLodDef {
  VfxQuality minQuality = VfxQuality::Low;
  // Emission / count multipliers for Low, Medium, High, Ultra.
  Array<float, 4> scale = {0.35f, 0.65f, 1.0f, 1.25f};
};

// ---------------------------------------------------------------------------
// Emitters

struct VfxShapeDef {
  enum class Kind : uint8_t { Point, Line, Arc, Circle, Ring, Box, Poly, Path };
  enum class EmitFrom : uint8_t { Volume, Edge };
  Kind kind = Kind::Point;
  EmitFrom emitFrom = EmitFrom::Volume;
  VfxScalar radius;        // Arc / Circle / Ring
  VfxScalar innerRadius;   // Ring
  VfxScalar angleFrom;     // Arc, radians, relative to the component frame
  VfxScalar angleTo;
  VfxVector halfSize;      // Box
  VfxVector from;          // Line (local)
  VfxVector to;
  List<Vec2F> points;      // Poly (local)
  size_t pathParam = 0;    // Path: points param ("$points") or the attachment's motion history
  bool pathFromMotion = false;
};

struct VfxSurfaceSnapDef {
  enum class Probe : uint8_t { None, Down, Perpendicular, Nearest };
  Probe probe = Probe::None;
  float maxDistance = 1.5f; // world units
  bool align = true;        // particle "up" = surface normal
  bool requireSurface = false; // drop the particle when no surface is found
  float leanToMotion = 0.0f;   // 0..1 tilt toward the emitter's direction of travel
};

struct VfxEmitterDef {
  enum class Mode : uint8_t { Burst, Rate, Distance };
  enum class Direction : uint8_t { Param, Fixed, ShapeNormal, Radial, Tangent, Inherit, Random };

  Mode mode = Mode::Burst;
  VfxScalar count;          // Burst
  List<pair<float, VfxScalar>> bursts; // extra bursts at times
  VfxScalar rate;           // Rate: particles / second (curve over the emission window)
  VfxScalar spacing;        // Distance: world units between spawns
  VfxScalar duration;       // emission window (Rate / Distance); unset = while the instance lives
  unsigned maxParticles = 256;

  VfxShapeDef shape;
  VfxSurfaceSnapDef surfaceSnap;

  Direction direction = Direction::Param;
  VfxScalar angle;          // Fixed: radians in the component frame
  VfxScalar spread;         // total cone in radians
  VfxScalar speed;
  float inheritVelocity = 0.0f;
};

// ---------------------------------------------------------------------------
// Particles

struct VfxCollisionDef {
  enum class Mode : uint8_t { None, Bounce, Stick, Die };
  Mode mode = Mode::None;
  float restitution = 0.35f;
  float friction = 0.6f;
  bool liquids = false;     // collide with liquid surfaces
  float probeEvery = 0.0f;  // seconds between tile checks (0 = every update)
};

struct VfxParticleDef {
  enum class Render : uint8_t { Sprite, Quad, Glow, Streak };
  Render render = Render::Sprite;
  VfxImageDef image;

  VfxScalar life;
  VfxScalar size;            // world pixels for Quad/Glow/Streak width; image scale for Sprite
  VfxScalar aspect;          // x/y stretch (1 = square)
  VfxScalar rotation;        // initial, radians
  VfxScalar angularVelocity;
  bool alignToVelocity = false;
  VfxColor color;
  VfxScalar alpha;
  VfxScalar streakLength;    // Streak: world pixels, or "velocityScale" seconds
  bool streakFromVelocity = true;

  // Motion
  VfxVector gravity;         // world units / s^2 (Starbound gravity is ~ -80)
  VfxScalar drag;            // 1/s exponential
  float windFactor = 0.0f;
  VfxScalar velocityOverLife; // multiplier curve
  struct Turbulence { float strength = 0; float frequency = 0.5f; float speed = 0.5f; } turbulence;
  struct Attractor {
    enum class Target : uint8_t { None, Origin, Param, Entity };
    Target target = Target::None;
    size_t param = 0;
    float strength = 0;      // acceleration toward the target
    float killRadius = 0;    // particle dies inside this radius (charge-up gathering)
  } attractor;
  struct Orbit { float angularSpeed = 0; Maybe<VfxCurve> radius; } orbit;
  VfxCollisionDef collision;

  // Optional per-particle trail (rendered by the ribbon runtime).
  Maybe<size_t> trailComponent; // index of a Ribbon component with source "particles"
};

// ---------------------------------------------------------------------------
// Geometric components

struct VfxRibbonDef {
  enum class Source : uint8_t { Attachment, Param, Particles };
  enum class UvMode : uint8_t { Stretch, Tile };
  Source source = Source::Attachment;
  size_t pointParam = 0;        // Param: a moving point param updated by sustain/SetParams
  float maxAge = 0.25f;         // seconds a point survives
  float maxLength = 0.0f;       // world units (0 = unlimited)
  float minSegment = 0.125f;    // world units between recorded points
  VfxCurve widthAlong;          // world pixels, head (0) -> tail (1)
  VfxGradient colorAlong;
  VfxScalar alpha;              // over instance life (fade on stop)
  VfxImageDef image;
  UvMode uvMode = UvMode::Stretch;
};

struct VfxBeamDef {
  VfxVector from;               // default "$points"[0] or the attachment
  VfxVector to;                 // default "$points"[last]
  float segmentLength = 0.5f;   // world units per jitter segment
  VfxScalar jitter;             // world units, perpendicular
  float flickerRate = 20.0f;    // re-rolls of the jitter per second (0 = frozen)
  float bulge = 0.0f;           // arc curvature (fraction of length)
  struct Branches { float chance = 0; float length = 0.35f; float angle = 0.6f; int depth = 1; } branches;
  VfxScalar width;              // world pixels
  VfxScalar reveal;             // 0..1 over life: how much of the beam exists (grows from source)
  VfxColor color;
  VfxImageDef image;            // optional texture along the beam
};

struct VfxRingDef {
  VfxScalar radius;             // world units over life
  VfxScalar thickness;          // world pixels over life
  VfxScalar angleFrom;          // partial rings
  VfxScalar angleTo;
  int segments = 0;             // 0 = auto (one per ~2 world pixels of circumference, max 96)
  VfxColor color;
  VfxImageDef image;            // u along the circumference, v across
  VfxScalar wobble;             // radial noise amplitude, world pixels
};

struct VfxArcDef {
  VfxScalar innerRadius;        // world units
  VfxScalar outerRadius;
  VfxScalar angleFrom;          // radians in the component frame (mirrored with facing)
  VfxScalar angleTo;
  VfxCurve sweep;               // head position 0..1 over life
  float tailLength = 0.5f;      // fraction of the arc behind the head
  VfxGradient colorAlong;       // head (0) -> tail (1)
  VfxScalar alpha;
  int segments = 24;
};

struct VfxMeshDef {
  List<Vec2F> points;           // local polygon (world units)
  VfxColor color;
  VfxScalar alpha;
  VfxImageDef image;            // planar projection, 8 texels per world unit
};

struct VfxSpriteDef {
  VfxImageDef image;
  VfxScalar size;               // image scale (1 = one texel per world pixel)
  VfxScalar rotation;
  VfxColor color;
  VfxScalar alpha;
  bool flipWithFacing = true;
};

struct VfxDecalDef {
  enum class Surface : uint8_t { Floor, Any };
  VfxImageDef image;
  VfxVector size;               // world units
  VfxScalar life;
  float fadeIn = 0.05f;
  float fadeOut = 1.0f;
  Surface surface = Surface::Floor;
  unsigned maxPerInstance = 32;
  VfxColor color;
};

struct VfxLightDef {
  VfxColor color;               // 0..1 per channel, scaled to the light map range
  VfxScalar intensity;          // over life
  float flickerAmount = 0.0f;
  float flickerRate = 10.0f;
  bool pointLight = true;
};

struct VfxCameraDef {
  enum class Audience : uint8_t { Involved, Nearby, Always };
  Audience audience = Audience::Involved; // Involved: local player is params.sourceEntity / targetEntity / owner
  float radius = 30.0f;          // Nearby falloff radius in world units
  VfxScalar shake;               // trauma added (0..1); shake = trauma^2 * maxShake
  VfxScalar kick;                // world pixels along params.direction
  float kickTime = 0.08f;
  VfxColor flashColor;
  VfxScalar flashAlpha;          // over component life
  float duration = 0.2f;
};

struct VfxSoundDef {
  List<String> pool;
  VfxScalar volume;
  VfxScalar pitch;
  bool loop = false;
};

struct VfxNumberDef {
  size_t valueParam = 0;         // "$value"
  VfxImageDef font;              // frames "0".."9" plus optional "+", "-", "!" glyphs
  int spacing = 1;               // texels between glyphs
  VfxScalar scale;               // over life (pop)
  VfxColor color;
  VfxColor outline;
  VfxVector velocity;
  VfxVector gravity;
  VfxScalar alpha;
};

struct VfxEntityFlashDef {
  size_t entityParam = 0;        // default "$targetEntity"
  VfxColor color;                // flash colour
  VfxScalar amount;              // 0..1 over life ("?fade=<color>=<amount>")
  VfxScalar shake;               // world pixels over life (jitter of the drawables)
  float duration = 0.12f;
};

struct VfxSubEffectDef {
  String effect;
  VfxScalar count;
  JsonObject params;             // values may be "$bindings" of this instance
  bool attachToParent = false;
};

struct VfxComponentDef {
  String id;
  VfxComponentKind kind = VfxComponentKind::Particles;
  VfxCondition condition;
  VfxScalar delay;
  Maybe<VfxScalar> duration;     // component life (default: definition duration or until finished)
  VfxVector offset;              // component frame origin relative to the instance origin
  bool alignToDirection = true;  // rotate the frame by params.direction / mirror by facing
  bool localSpace = false;       // particles move with the frame (attached auras)
  VfxRenderDef render;
  VfxLodDef lod;

  MVariant<VfxEmitterDef, VfxSpriteDef, VfxRibbonDef, VfxBeamDef, VfxRingDef, VfxArcDef, VfxMeshDef,
      VfxDecalDef, VfxLightDef, VfxCameraDef, VfxSoundDef, VfxNumberDef, VfxEntityFlashDef, VfxSubEffectDef> config;
  // Particles components carry both an emitter (config) and the particle def.
  Maybe<VfxParticleDef> particle;
};

struct VfxEventDef {
  enum class Trigger : uint8_t { Spawn, Death, Collide, Stop, Turn, Time };
  Trigger trigger = Trigger::Death;
  size_t component = 0;          // source component ("from")
  float time = 0.0f;             // Time trigger
  float turnAngle = 0.5f;        // Turn: radians of direction change of the attachment
  float chance = 1.0f;
  unsigned maxPerFrame = 8;
  // Exactly one of:
  Maybe<String> effect;          // spawn another definition at the event position
  Maybe<size_t> burstComponent;  // or burst a component of this instance at the event position
  JsonObject params;             // "$bindings" + "@event.*" (position, velocity, normal, color)
};

class VfxDefinition {
public:
  // Never throws for content errors: problems are reported to the context and
  // the returned definition has `valid() == false` (plays nothing).
  static VfxDefinitionPtr compile(Json const& config, VfxParseContext& context);

  bool valid() const;
  String const& name() const;
  String const& assetPath() const;
  String const& category() const;     // gallery grouping, e.g. "hit/fire"
  StringList const& tags() const;
  Json const& preview() const;        // default params for the gallery
  Json const& source() const;         // original JSON (debug / gallery)

  // nullopt = lives until stopped and all components finished.
  Maybe<float> duration() const;
  bool loops() const;
  VfxPriority priority() const;
  float cullRadius() const;           // world units around the origin used for view culling
  EntityRenderLayer defaultLayer() const;

  List<VfxParamDecl> const& params() const;
  List<VfxComponentDef> const& components() const;
  List<VfxEventDef> const& events() const;

  // Every definition name referenced by sub effects / events (validation, preloading).
  StringList referencedEffects() const;

private:
  bool m_valid = false;
  String m_name;
  String m_assetPath;
  String m_category;
  StringList m_tags;
  Json m_preview;
  Json m_source;
  Maybe<float> m_duration;
  bool m_loops = false;
  VfxPriority m_priority = VfxPriority::Normal;
  float m_cullRadius = 8.0f;
  EntityRenderLayer m_defaultLayer = 0;
  List<VfxParamDecl> m_params;
  List<VfxComponentDef> m_components;
  List<VfxEventDef> m_events;
};

}
