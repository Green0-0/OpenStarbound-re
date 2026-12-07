#pragma once

// Lua APIs of the VFX system (DESIGN.md section 6.1).
//
//  * `vfx` table: client-side contexts that have a WorldClient (universe client
//    scripts, panes, debug-scenario host, sbtest client host, world client
//    script contexts). Talks to the VfxSystem directly.
//  * `localAnimator.*Vfx`: entity animation scripts (LuaAnimationComponent:
//    active items, monsters, NPCs, players, objects, vehicles). Requests are
//    queued in a VfxRequestQueue and forwarded by the entity through
//    RenderCallback::addVfx, like particles.
//  * `world.spawnVfx`: every world context; local on clients, broadcast as a
//    WorldVfxEventPacket on servers (registered by StarWorldLuaBindings).

#include "StarLua.hpp"
#include "StarVfxTypes.hpp"

namespace Star {

STAR_CLASS(VfxSystem);

// Per-entity request queue owned by LuaAnimationComponent.
class VfxRequestQueue {
public:
  VfxHandle spawn(String const& effect, VfxParams params, VfxSpawnOptions options);
  void sustain(String const& key, String const& effect, VfxParams params, VfxSpawnOptions options);
  void stop(VfxHandle handle, VfxStopMode mode);
  void stopKey(String const& key, VfxStopMode mode);
  void setParams(VfxHandle handle, VfxParams params);

  List<VfxRequest> take();
  // Stops every handle / key this queue created (context shutdown).
  void stopAll();

private:
  List<VfxRequest> m_pending;
  List<VfxHandle> m_handles;
  StringSet m_keys;
};

namespace LuaBindings {
  // `vfx` table. `system` may be null (headless / no world): every call is then
  // a silent no-op returning nil / false.
  LuaCallbacks makeVfxCallbacks(function<VfxSystem*()> system);

  // Adds spawnVfx / sustainVfx / stopVfx / setVfxParams to an existing
  // localAnimator callback table.
  void addLocalAnimatorVfxCallbacks(LuaCallbacks& callbacks, VfxRequestQueue* queue);

  // Lua table -> params / options (shared by all bindings). Options keys:
  // attach = { entity, anchor, offset, followFacing, followRotation },
  // priority = "ambient" | "normal" | "important" | "critical".
  VfxParams vfxParamsFromLua(Json const& table);
  VfxSpawnOptions vfxOptionsFromLua(Json const& table, EntityId defaultOwner);
}

}
