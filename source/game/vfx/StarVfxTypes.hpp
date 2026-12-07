#pragma once

// Shared value types of the VFX system (doc/vfx/DESIGN.md sections 3-4).
//
// Everything in source/game/vfx is client-side presentation: it is compiled into
// the game library (so WorldClient, entities and Lua bindings can reference it),
// but a server never instantiates a VfxSystem. Nothing here is ever serialized
// per particle; the only networked VFX data is a VfxRequest-like event packet
// (WorldVfxEventPacket, DESIGN.md 4.4) carrying a name and a small param object.

#include "StarJson.hpp"
#include "StarBiMap.hpp"
#include "StarMap.hpp"
#include "StarVector.hpp"
#include "StarRect.hpp"
#include "StarColor.hpp"
#include "StarAssetPath.hpp"
#include "StarGameTypes.hpp"
#include "StarEntityRenderingTypes.hpp"

namespace Star {

STAR_CLASS(VfxDefinition);

// Client-unique id of a live effect instance. 0 = none. Handles are allocated
// from one process-wide counter (allocateVfxHandle) so that requests queued by
// entity animation scripts can name their instance before the VfxSystem sees
// the request.
typedef uint64_t VfxHandle;
VfxHandle const NullVfxHandle = 0;
VfxHandle allocateVfxHandle();

// How a primitive is composited. Alpha and Additive share one premultiplied
// batch (per-vertex additive factor, DESIGN.md 2.2); Multiply is a separate
// batch drawn first in its layer; Distortion primitives go to the distortion
// buffer and never into the colour buffer.
enum class VfxBlend : uint8_t {
  Alpha,
  Additive,
  Multiply,
  Distortion
};
extern EnumMap<VfxBlend> const VfxBlendNames;

// Global quality level (setting postProcessGroups.reVfx.parameters.quality).
// Off disables the system entirely (legacy visuals only).
enum class VfxQuality : uint8_t {
  Off,
  Low,
  Medium,
  High,
  Ultra
};
extern EnumMap<VfxQuality> const VfxQualityNames;

// Budget priority: under pressure lower priorities lose emission first.
enum class VfxPriority : uint8_t {
  Ambient,   // weather-like, decorative loops
  Normal,    // other entities' effects
  Important, // effects involving the local player (their hits, their weapon)
  Critical   // never culled by budget (telegraphs of enemy attacks)
};
extern EnumMap<VfxPriority> const VfxPriorityNames;

enum class VfxStopMode : uint8_t {
  Graceful, // emitters stop, live particles / ribbons finish their life
  Immediate // instance removed this frame
};

// Where an instance lives.
struct VfxAttachment {
  // Entity to follow. NullEntityId = world anchored at params.position.
  EntityId entity = NullEntityId;
  // Named anchor on the entity, resolved by VfxWorldContext::anchor:
  // "" / "position", "center", "feet", "head", "hand", "aim", "top".
  String anchor;
  // Offset from the anchor in world units (x mirrored with the entity facing
  // when followFacing is set).
  Vec2F offset;
  bool followFacing = true;
  bool followRotation = false;
  // What happens when the entity disappears: true = the instance is stopped
  // gracefully and stays where the entity was last seen.
  bool stopOnDetach = true;
};

// Caller-supplied parameters. The well-known fields are typed for speed; every
// other key travels in `extra` and is matched by name against the parameters
// a definition declares ("$name" bindings, DESIGN.md 3.4).
struct VfxParams {
  VfxParams() = default;
  // Accepts any JSON object; well-known keys are moved into the typed fields.
  // Unknown value types are kept in extra and validated against the
  // definition's declarations when the instance is created.
  static VfxParams fromJson(Json const& json);
  Json toJson() const;

  // Overwrites every field present in `other` (used by SetParams / sustain).
  void merge(VfxParams const& other);

  Maybe<Vec2F> position;   // world position (required unless attached)
  Maybe<Vec2F> direction;  // unit direction (default {1, 0} * facing)
  Maybe<Vec2F> velocity;   // inherited by emitters with inheritVelocity
  Maybe<float> scale;      // uniform size multiplier (default 1)
  Maybe<float> intensity;  // 0..n strength (hit weight, charge progress, ...)
  Maybe<float> rotation;   // radians
  Maybe<int> facing;       // -1 / 1
  Maybe<uint64_t> seed;    // deterministic randomisation (default: derived)
  Maybe<String> element;   // "physical" | "fire" | "ice" | "electric" | "poison" | "cosmic" | "shadow" | mod elements
  Maybe<Color> color;      // overrides the "@element.primary" palette entry
  Maybe<Color> color2;     // overrides "@element.secondary"
  Maybe<EntityId> sourceEntity;
  Maybe<EntityId> targetEntity;
  Maybe<List<Vec2F>> points; // beams / ribbons / paths, world coordinates
  JsonObject extra;
};

// Options that are not part of the look: ownership and budget.
struct VfxSpawnOptions {
  VfxAttachment attachment;
  VfxPriority priority = VfxPriority::Normal;
  // Entity that requested the effect (auto-stops with it unless detached).
  EntityId owner = NullEntityId;
  // Pre-allocated handle (from allocateVfxHandle) or NullVfxHandle.
  VfxHandle handle = NullVfxHandle;
  // Time already elapsed in the effect (used to start mid-way, e.g. late join).
  float startTime = 0.0f;
};

// Command stream from entities / scripts to the VfxSystem. Entities collect
// these during render (RenderCallback::addVfx) exactly like particles.
enum class VfxRequestType : uint8_t {
  Spawn,     // one instance, lives until its definition ends or Stop
  Sustain,   // keyed instance kept alive while re-requested every frame
  Stop,      // handle or sustain key
  SetParams, // handle or sustain key
};

struct VfxRequest {
  VfxRequestType type = VfxRequestType::Spawn;
  String effect;        // definition name (Spawn / Sustain)
  String key;           // Sustain key (scoped to the requesting entity)
  VfxHandle handle = NullVfxHandle;
  VfxParams params;
  VfxSpawnOptions options;
  VfxStopMode stopMode = VfxStopMode::Graceful;
};

// ---------------------------------------------------------------------------
// Render data produced by VfxSystem::render and consumed by
// rendering/StarVfxPainter. Positions are WORLD coordinates (tiles); the
// painter applies the camera transform and pixel snapping.

// Interned texture reference (image path incl. frame and directives).
typedef uint32_t VfxTextureId;
VfxTextureId const NullVfxTextureId = 0; // = untextured (white)

// Thread-safe intern table shared by the runtime (writer) and the painter
// (reader). Ids are stable for the process lifetime.
class VfxTextureTable {
public:
  static VfxTextureId intern(AssetPath const& path);
  static AssetPath path(VfxTextureId id);
  // Size in pixels of the interned image (0,0 for missing / untextured).
  static Vec2U size(VfxTextureId id);
};

enum VfxVertexFlags : uint8_t {
  VfxVertexSnap = 1 << 0,     // snap the screen position to the world-pixel grid
  VfxVertexLit = 1 << 1,      // multiply by the light map (default: fullbright)
};

struct VfxVertex {
  Vec2F position;      // world space
  Vec2F uv;            // texture pixels (0..width, 0..height)
  Vec4B color;         // straight (non premultiplied) RGBA
  uint8_t additive = 0;  // 0 = alpha blend .. 255 = fully additive
  uint8_t emissive = 0;  // HDR boost feeding bloom: rgb *= 1 + emissive/255 * emissiveScale
  uint8_t flags = VfxVertexSnap;
  uint8_t pad = 0;
};

enum class VfxPrimitiveKind : uint8_t { Triangles, Quads };

struct VfxDrawCommand {
  VfxTextureId texture = NullVfxTextureId;
  VfxPrimitiveKind kind = VfxPrimitiveKind::Quads;
  bool multiply = false;   // multiply batch (drawn before the premultiplied batch)
  uint32_t firstVertex = 0;
  uint32_t vertexCount = 0; // multiple of 3 (Triangles) or 4 (Quads)
};

struct VfxLayerBatch {
  List<VfxVertex> vertices;
  List<VfxDrawCommand> commands;

  bool empty() const;
  void clear();
};

struct VfxScreenFlash {
  Vec4F color;   // straight RGBA, alpha already scaled by the user setting
  bool additive = true;
};

struct VfxRenderData {
  // Batches keyed by the entity render layer they are drawn with
  // (DESIGN.md 2.3: drawn right after the entity drawables of that layer).
  Map<EntityRenderLayer, VfxLayerBatch> layers;
  // Distortion primitives (drawn once into the distortion buffer).
  VfxLayerBatch distortion;
  Maybe<VfxScreenFlash> screenFlash;

  void clear();
};

// Per-entity presentation tweaks requested by effects (hit flash, hit shake),
// applied by WorldClient::render to the entity's drawables.
struct VfxEntityFx {
  String directives;   // image directives appended to every image drawable (e.g. "?fade=ffffff=0.6")
  Vec2F offset;        // world units, already pixel snapped
};

// Debug / test statistics (vfx.stats()).
struct VfxStats {
  unsigned instances = 0;
  unsigned particles = 0;
  unsigned ribbons = 0;
  unsigned decals = 0;
  unsigned culledInstances = 0;
  unsigned budgetDrops = 0;       // particles not emitted because of the budget, this frame
  unsigned networkEvents = 0;     // WorldVfxEventPackets received since start
  float updateMs = 0.0f;
  float renderMs = 0.0f;
  VfxQuality quality = VfxQuality::High;

  Json toJson() const;
};

}
