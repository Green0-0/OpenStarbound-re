#pragma once

// Runtime side of the components (one runtime object per component per
// instance). DESIGN.md 3.5-3.8 describe the behaviour of each kind. The
// implementations are split by family:
//   StarVfxParticles.cpp  Particles (emitters, particle pool, collisions, events)
//   StarVfxGeometry.cpp   Sprite, Ribbon, Beam, Ring, Arc, Mesh
//   StarVfxDecal.cpp      Decal
//   StarVfxAux.cpp        Light, Camera, Sound, Number, EntityFlash, SubEffect

#include "StarVfxDefinition.hpp"
#include "StarLightSource.hpp"
#include "StarMixer.hpp"

namespace Star {

class VfxInstance;
class VfxWorldContext;

// Event raised by a component for the instance's event table (death /
// collision of a particle, a turn of the attachment, ...).
struct VfxComponentEvent {
  VfxEventDef::Trigger trigger;
  size_t component;
  Vec2F position;
  Vec2F velocity;
  Vec2F normal;
  Vec4F color;
};

// Append-only writer into VfxRenderData used by every runtime's render().
class VfxRenderSink {
public:
  explicit VfxRenderSink(VfxRenderData& data);

  // Selects the batch for a layer / blend; subsequent quads go there.
  void begin(EntityRenderLayer layer, VfxBlend blend);
  // Quad corners in world space, counter-clockwise from the lower left.
  void quad(VfxTextureId texture, Vec2F const (&corners)[4], Vec2F const (&uvs)[4], Vec4B color,
      uint8_t additive, uint8_t emissive, uint8_t flags);
  void triangle(VfxTextureId texture, Vec2F const (&corners)[3], Vec2F const (&uvs)[3], Vec4B color,
      uint8_t additive, uint8_t emissive, uint8_t flags);
  // Axis-aligned or rotated sprite centred at `center` (size in world units).
  void sprite(VfxTextureId texture, Vec2F center, Vec2F size, float rotation, bool flipX, Vec4B color,
      uint8_t additive, uint8_t emissive, uint8_t flags);

  void setScreenFlash(VfxScreenFlash flash);

private:
  VfxRenderData* m_data;
  VfxLayerBatch* m_batch;
  bool m_multiply;
};

class VfxComponentRuntime {
public:
  virtual ~VfxComponentRuntime() = default;

  // Called once when the component's delay has elapsed.
  virtual void start(VfxInstance& instance) = 0;
  // Fixed-step update (dt = VfxSystemConfig::fixedStep * timeScale).
  virtual void update(VfxInstance& instance, VfxWorldContext const& world, float dt) = 0;
  // Graceful: stop emitting, let live elements finish. Immediate: drop all.
  virtual void stop(VfxStopMode mode) = 0;
  virtual bool finished() const = 0;

  virtual void render(VfxInstance const& instance, VfxRenderSink& sink) const = 0;

  // Optional outputs (default: nothing).
  virtual void collectLights(VfxInstance const& instance, List<LightSource>& out) const;
  virtual void pullAudio(List<AudioInstancePtr>& out);
  virtual void collectEvents(List<VfxComponentEvent>& out);

  // Budget accounting.
  virtual unsigned liveElements() const = 0;
};

typedef unique_ptr<VfxComponentRuntime> VfxComponentRuntimeUPtr;

// Factory: one runtime per VfxComponentDef kind.
VfxComponentRuntimeUPtr makeVfxComponentRuntime(VfxComponentDef const& def, size_t componentIndex);

}
