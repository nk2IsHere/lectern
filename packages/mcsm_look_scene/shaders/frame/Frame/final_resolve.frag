#version 460 core
// Minecraft2.exe's FX_FinalResolve for a picture of the extended range, of
// our own design over quad.vert's rectangle: the global levels on the way to
// the back buffer with their lower clamp at 0 and without the upper one at 1
// (formats/s2/frame.md "The pass list").
precision highp float;

// The exe's BufferScene, of which the levels are read.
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

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 frag_color;

void main() {
  vec4 c = texture(sampler2D(source, source_S), uv);
  vec3 graded =
      max(c.rgb * Scene.sGlobalLevelScalar + Scene.sGlobalLevelAdder, 0.0);
  frag_color = vec4(exp2(log2(graded) * Scene.sGlobalLevelIntensity), c.a);
}
