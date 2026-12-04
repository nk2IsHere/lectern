// Minecraft2.exe's BufferSimple, as the slice's buffers.glsl lays it out.
uniform BufferSimple {
  vec4 sSimpleColor;
  vec4 sClipPlane;
  vec4 sTextureMatrix0;
  vec2 sTextureMatrix1;
  float sTextSmoothness;
  vec4 sPrimitiveParams;
  uvec2 sCopyOffset;
  uvec2 sCopySize;
  uint sIndex;
} Simple;
