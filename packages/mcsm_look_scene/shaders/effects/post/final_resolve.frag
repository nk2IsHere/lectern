#version 460 core
// vertex post/screen.vert
// The frame into the back buffer through the global levels, its contrast,
// brightness and gamma (formats/s2/frame.md "The pass list"). In the
// extended range the levels keep the range above 1.
precision highp float;

#include "bodies/effect.glsl"

layout(constant_id = 0) const float EXTENDED_RANGE = 0.0;

// Minecraft2.exe's BufferScene, of which the levels are read.
uniform BufferScene {
  vec4 sColorPlaneColor;
  vec4 sFogColor;
  vec3 sShadowColor;
  float sBrushMipBias;
  vec2 sFogParams;
  float sShadowLightBleedReduction;
  float sShadowCinLightBleedReduction;
  vec2 sShadowMomentDepthBias;
  vec2 sShadowCinMomentDepthBias;
  vec4 sTetrahedralMatrices[12];
  float sShadowAtlasResolution;
  float sShadowAtlasInvResolution;
  float pad0;
  float pad1;
  float sHDRRange;
  float sGlobalLevelScalar;
  float sGlobalLevelAdder;
  float sGlobalLevelIntensity;
  mat4 sLineSamplingOffsets;
  float sNPRLineAlphaFalloff;
  float sNPRLineAlphaBias;
  float sNPRLineFalloff;
  float sNPRLineBias;
  float sMaterialSceneTime;
}
Scene;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 1) in vec4 uv;
layout(location = 0) out vec4 frag_color;

void main() {
  vec4 c = texture(sampler2D(source, source_S), uv.xy);
  vec3 levels = c.rgb * Scene.sGlobalLevelScalar + Scene.sGlobalLevelAdder;
  vec3 graded = FEATURE(EXTENDED_RANGE) ? max(levels, 0.0)
                                        : clamp(levels, 0.0, 1.0);
  frag_color = vec4(exp2(log2(graded) * Scene.sGlobalLevelIntensity), c.a);
}
