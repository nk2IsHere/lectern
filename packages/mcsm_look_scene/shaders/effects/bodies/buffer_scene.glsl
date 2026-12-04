// Minecraft2.exe's BufferScene, as the slice's buffers.glsl lays it out.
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
} Scene;
