#pragma once

// What the VFX runtime needs from the world, behind an interface so the runtime
// is unit-testable without a WorldClient (DESIGN.md 6.2). WorldClient owns the
// production implementation (WorldClientVfxContext in StarWorldClient.cpp);
// tests use a grid-backed mock.

#include "StarVfxTypes.hpp"
#include "StarLine.hpp"
#include "StarWorldGeometry.hpp"

namespace Star {

STAR_CLASS(VfxWorldContext);

struct VfxAnchor {
  Vec2F position;
  Vec2F velocity;
  float rotation = 0.0f;
  int facing = 1;       // -1 left, 1 right
  RectF bounds;         // world-space bound box of the entity (hit flash, auras)
  // Main render layer of the entity (RenderLayerMonster / Npc / Player /
  // Projectile ...), used to resolve the "Entity-1" / "Entity+1" layer tokens.
  EntityRenderLayer renderLayer = RenderLayerEffect;
};

struct VfxCollision {
  Vec2F point;
  Vec2F normal;         // unit, flat-surface corrected like StarMovementController bounces
};

class VfxWorldContext {
public:
  virtual ~VfxWorldContext() = default;

  virtual WorldGeometry geometry() const = 0;

  // Foreground collision (solid blocks and closed doors); platforms count only
  // for downward probes.
  virtual bool tileSolid(Vec2I const& tile) const = 0;
  virtual bool tileIsPlatform(Vec2I const& tile) const = 0;
  virtual bool liquidAt(Vec2I const& tile) const = 0;
  virtual Maybe<VfxCollision> lineCollision(Line2F const& line, bool includePlatforms) const = 0;

  virtual float wind() const = 0;

  // Entity anchors ("", "center", "feet", "head", "hand", "aim", "top").
  // nullopt when the entity does not exist on this client.
  virtual Maybe<VfxAnchor> anchor(EntityId entity, String const& anchorName) const = 0;

  virtual EntityId localPlayer() const = 0;
  virtual RectF viewRect() const = 0;     // world rect of the camera this frame
  virtual double time() const = 0;        // world client time, seconds
};

}
