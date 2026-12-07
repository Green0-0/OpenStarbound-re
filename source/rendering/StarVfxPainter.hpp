#pragma once

// Draws VfxRenderData with the Renderer (DESIGN.md 2.3-2.5). Owned by
// WorldPainter. Converts world-space VFX vertices to screen space with the
// camera, snaps flagged vertices to the world-pixel grid, resolves interned
// textures through the shared AssetTextureGroup, and issues:
//   * per layer: the multiply batch (RenderBlendMode::Multiply) then the
//     premultiplied batch (alpha + additive per vertex) with the "world" effect;
//   * once per frame: the distortion batch with the "vfxdistortion" effect into
//     the vfxDistortion frame buffer;
//   * the legacy Ember / Streak particle batches (StarVfxLegacy);
//   * the screen flash quad.

#include "StarRenderer.hpp"
#include "StarAssetTextureGroup.hpp"
#include "StarWorldCamera.hpp"
#include "StarVfxTypes.hpp"

namespace Star {

STAR_CLASS(VfxPainter);

class VfxPainter {
public:
  VfxPainter(RendererPtr renderer, AssetTextureGroupPtr textureGroup);

  void setCamera(WorldCamera const& camera);

  // Draws one layer batch with the current ("world") effect.
  void renderLayer(VfxLayerBatch const& batch);
  // Switches to "vfxdistortion", draws, switches back to "world". No-op when
  // the effect is not loaded (distortion disabled / config missing).
  void renderDistortion(VfxLayerBatch const& batch);
  void renderScreenFlash(VfxScreenFlash const& flash);

  // Per-frame uniforms of the post effects (world-pixel grid for bloom /
  // distortion quantisation): worldPixelGrid = (offsetX, offsetY, pixelRatio).
  void updatePostEffectParameters();

  void cleanup(int64_t textureTimeout);

private:
  TexturePtr texture(VfxTextureId id);
  Vec2F toScreen(VfxVertex const& vertex) const;

  RendererPtr m_renderer;
  AssetTextureGroupPtr m_textureGroup;
  WorldCamera m_camera;
  List<TexturePtr> m_textureCache;  // indexed by VfxTextureId, refreshed by cleanup()
};

}
