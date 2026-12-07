#pragma once

// One live effect: a definition + resolved params + attachment + per-component
// runtimes (DESIGN.md 4.2). Owned by VfxSystem; never shared.

#include "StarVfxComponents.hpp"
#include "StarVfxWorldContext.hpp"

namespace Star {

class VfxInstance {
public:
  VfxInstance(VfxDefinitionConstPtr definition, VfxParams params, VfxSpawnOptions options, uint64_t seed,
      VfxPalette const& palette);

  VfxHandle handle() const;
  VfxDefinition const& definition() const;
  VfxSpawnOptions const& options() const;

  // Re-resolves params (SetParams / sustain refresh). Spawn-time randomisation
  // of already emitted elements is not redone; emitters and continuous
  // components (beams, ribbons with param sources, lights) see the new values.
  void setParams(VfxParams const& params);
  VfxParams const& params() const;
  VfxResolvedParams const& resolved() const;

  // Resolves the attachment (if any), advances time, updates components and
  // collects their events. Returns false once the instance is finished.
  bool update(VfxWorldContext const& world, float dt);
  void stop(VfxStopMode mode);
  bool stopping() const;
  bool finished() const;

  void render(VfxRenderSink& sink) const;
  void collectLights(List<LightSource>& out) const;
  void pullAudio(List<AudioInstancePtr>& out);
  List<VfxComponentEvent> pullEvents();

  // Component frame: origin, unit x axis (direction, mirrored by facing), facing.
  Vec2F origin() const;
  Vec2F axis() const;
  int facing() const;
  Vec2F velocity() const;           // of the attachment / origin, world units per s
  bool attachmentLost() const;

  float age() const;                // seconds since spawn (startTime included)
  float normalizedAge() const;      // age / duration (0 when infinite)
  float lodScale() const;           // current quality multiplier (set by the system)
  void setLodScale(float scale);
  VfxRng const& rng() const;

  // Sustain bookkeeping (VfxSystem).
  void touch(uint64_t frame);
  uint64_t lastTouched() const;

private:
  VfxDefinitionConstPtr m_definition;
  VfxParams m_params;
  VfxResolvedParams m_resolved;
  VfxSpawnOptions m_options;
  VfxRng m_rng;
  List<VfxComponentRuntimeUPtr> m_components;
  List<float> m_componentDelays;
  List<VfxComponentEvent> m_events;
  Vec2F m_origin;
  Vec2F m_axis;
  int m_facing = 1;
  Vec2F m_velocity;
  float m_age = 0.0f;
  float m_lodScale = 1.0f;
  bool m_stopping = false;
  bool m_attachmentLost = false;
  uint64_t m_lastTouched = 0;
};

}
