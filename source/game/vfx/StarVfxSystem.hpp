#pragma once

// World-level VFX manager, one per WorldClient (DESIGN.md 4). Owns every live
// instance, enforces quality / budgets / culling, turns VfxRequests into
// instances, and produces render data, light sources, audio, camera shake /
// screen flash and per-entity hit reactions for the frame.
//
// Threading: everything is called from the client main thread (WorldClient
// update / render). VfxTextureTable is the only shared state.

#include "StarVfxInstance.hpp"
#include "StarVfxDatabase.hpp"

namespace Star {

STAR_CLASS(VfxSystem);

class VfxSystem {
public:
  explicit VfxSystem(VfxWorldContextPtr world);
  ~VfxSystem();

  // ---- settings (read from configuration by WorldClient once per second)
  void setQuality(VfxQuality quality);
  VfxQuality quality() const;
  void setShakeScale(float scale);          // accessibility: 0 disables shake / kick
  void setFlashesEnabled(bool enabled);     // accessibility: screen flashes
  void setEnabled(bool enabled);            // reVfx group kill switch (clears everything when false)
  bool enabled() const;

  // ---- time control (gallery and screenshot tests; never used in normal play)
  void setTimeScale(float scale);
  float timeScale() const;
  void setPaused(bool paused);
  bool paused() const;
  void step(unsigned frames);               // advances exactly `frames` fixed steps while paused

  // ---- spawning (client-local; nothing here is networked)
  VfxHandle spawn(String const& effect, VfxParams params, VfxSpawnOptions options = {});
  VfxHandle spawn(VfxDefinitionConstPtr definition, VfxParams params, VfxSpawnOptions options = {});
  // Keyed instance kept alive while sustained at least once per frame; when a
  // frame passes without a sustain it is stopped gracefully. The key is scoped
  // by options.owner, so two entities may use the same key.
  VfxHandle sustain(String const& key, String const& effect, VfxParams params, VfxSpawnOptions options = {});
  void stop(VfxHandle handle, VfxStopMode mode = VfxStopMode::Graceful);
  void stopKey(EntityId owner, String const& key, VfxStopMode mode = VfxStopMode::Graceful);
  void setParams(VfxHandle handle, VfxParams const& params);
  bool alive(VfxHandle handle) const;
  // Stops everything owned by / attached to an entity (entity removed).
  void stopAllFor(EntityId entity, VfxStopMode mode = VfxStopMode::Graceful);

  // Requests collected from render callbacks / animators / Lua queues.
  void handleRequests(List<VfxRequest> requests, EntityId owner);

  // ---- frame
  // Accumulates dt and runs fixed steps (VfxSystemConfig::fixedStep).
  void update(float dt);
  // Fills render data for the current view (instances outside view + padding
  // are culled from rendering; their simulation follows the definition's cull mode).
  void render(VfxRenderData& out) const;
  void collectLights(List<LightSource>& out) const;
  List<AudioInstancePtr> pullAudio();

  // Camera offset for this frame in world units (already pixel snapped and
  // scaled by the shake setting) and the screen flash, if any.
  Vec2F cameraOffset() const;
  Maybe<VfxScreenFlash> screenFlash() const;
  // Entity hit reactions (flash directives, jitter) active this frame.
  Maybe<VfxEntityFx> entityFx(EntityId entity) const;

  VfxStats stats() const;
  void clear();

  // Used by components: global trauma / flash / entity fx accumulation.
  void addTrauma(float trauma, Vec2F kick);
  void addFlash(Vec4F color, float duration, bool additive);
  void addEntityFx(EntityId entity, VfxEntityFx fx);

private:
  struct SustainKey {
    EntityId owner;
    String key;
    bool operator<(SustainKey const& other) const;
  };

  VfxInstance* instance(VfxHandle handle);
  void fixedStep(float dt);
  void spawnEvents(VfxInstance& parent, List<VfxComponentEvent> const& events, unsigned depth);
  bool admit(VfxDefinition const& definition, VfxPriority priority);

  VfxWorldContextPtr m_world;
  VfxDatabaseConstPtr m_database;
  Map<VfxHandle, unique_ptr<VfxInstance>> m_instances;
  Map<SustainKey, VfxHandle> m_sustained;
  VfxQuality m_quality = VfxQuality::High;
  float m_shakeScale = 1.0f;
  bool m_flashesEnabled = true;
  bool m_enabled = true;
  float m_timeScale = 1.0f;
  bool m_paused = false;
  unsigned m_pendingSteps = 0;
  float m_accumulator = 0.0f;
  uint64_t m_frame = 0;
  float m_trauma = 0.0f;
  Vec2F m_kick;
  Vec2F m_cameraOffset;
  Maybe<VfxScreenFlash> m_flash;
  float m_flashTime = 0.0f;
  HashMap<EntityId, VfxEntityFx> m_entityFx;
  VfxStats m_stats;
};

}
