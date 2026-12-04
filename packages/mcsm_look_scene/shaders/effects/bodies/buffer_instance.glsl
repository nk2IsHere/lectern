// Minecraft2.exe's BufferInstance, as the slice's buffers.glsl lays it out.
uniform BufferInstance {
  vec4 sLightmapTransform;
  vec4 sTexCoordTransform0;
  vec4 sTexCoordTransform1;
  vec4 sTexCoordTransform2;
  vec4 sTexCoordTransform3;
  vec3 sMeshPositionScale;
  float sBatchLightmapIntensity;
  vec3 sMeshPositionOffset;
  float sAlphaRef;
  vec3 sMeshPositionWScale;
  float sLightmapPageIndex;
} Instance;
