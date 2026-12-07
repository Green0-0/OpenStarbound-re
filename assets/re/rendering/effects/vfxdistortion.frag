#version 140

uniform sampler2D texture0;
uniform sampler2D texture1;
uniform sampler2D texture2;
uniform sampler2D texture3;
uniform float maxOffset;          // world pixels at full strength
uniform float distortionStrength; // user setting 0..1

in vec2 fragmentTextureCoordinate;
in vec2 fragmentTexelCoordinate;
flat in int fragmentTextureIndex;
flat in int fragmentProcedural;
in vec4 fragmentColor;

out vec4 outColor;

void main() {
  // Derivatives first (outside any non-uniform branch): how the texel
  // coordinate changes per screen pixel, i.e. the quad's rotation / flip /
  // scale in texture space.
  vec2 du = dFdx(fragmentTexelCoordinate);
  vec2 dv = dFdy(fragmentTexelCoordinate);

  vec2 offset;
  if (fragmentProcedural == 1) {
    // Direction already in world (= screen) orientation.
    offset = fragmentColor.rg * 2.0 - 1.0;
  } else {
    vec4 texel;
    if (fragmentTextureIndex == 3)
      texel = texture(texture3, fragmentTextureCoordinate);
    else if (fragmentTextureIndex == 2)
      texel = texture(texture2, fragmentTextureCoordinate);
    else if (fragmentTextureIndex == 1)
      texel = texture(texture1, fragmentTextureCoordinate);
    else
      texel = texture(texture0, fragmentTextureCoordinate);
    if (texel.a <= 0.0)
      discard;

    vec2 local = (texel.rg * 2.0 - 1.0) * texel.a;
    // texel = J * screen with J = [du dv] (columns); map the texture-space
    // vector back to screen space with J^-1 and keep its original length.
    float det = du.x * dv.y - dv.x * du.y;
    if (abs(det) < 1e-8)
      discard;
    vec2 screenDirection = vec2(dv.y * local.x - dv.x * local.y, du.x * local.y - du.y * local.x) / det;
    float screenLength = length(screenDirection);
    offset = screenLength > 0.0 ? screenDirection / screenLength * length(local) : vec2(0.0);
  }

  offset *= fragmentColor.a * maxOffset * distortionStrength;
  outColor = vec4(offset, 0.0, 1.0);
}
