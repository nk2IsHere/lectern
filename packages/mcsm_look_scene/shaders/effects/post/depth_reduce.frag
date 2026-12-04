#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// Our own first steps of the depth reduction (CS_DepthReduction_Pass0 of
// Minecraft2.exe): the nearest and farthest drawn depth of each 16 x 16 texels
// (nearest, nearest marked, farthest, farthest marked), in two draws of
// 4 x 4 (NEXT the second). Minimum and maximum are exact in
// any order and the 16-bit target rounds the same way whichever is taken
// first, so the texels are the compute pass's; as draws they cost a
// quarter of it (1.3 ms of a 3600 x 2025 view as a dispatch, whose
// threads wait on their fetches).
precision highp float;
precision highp int;

// static NEXT
#if !NEXT
// The second step declares no uniform block. On Vulkan a block that a stage
// declares but never reads still takes a uniform buffer in the pipeline's
// layout. The draw binds no buffer there and the driver fails.
#include "bodies/buffer_camera.glsl"
#endif

uniform texture2D Mcsm_DepthSource;
#if !NEXT
uniform utexture2D Mcsm_DepthStencil;
#endif
layout(location = 0) out vec4 o0;

vec4 source(ivec2 at) {
#if NEXT
  return texelFetch(Mcsm_DepthSource, at, 0);
#else
  uint stencil = texelFetch(Mcsm_DepthStencil, at, 0).y;
  if ((stencil & 3u) == 0u) return vec4(1.0, 1.0, 0.0, 0.0);
  float near = Camera.sCameraNear, far = Camera.sCameraFar;
  float raw = texelFetch(Mcsm_DepthSource, at, 0).x;
  float depth = clamp((raw * far - near) / (far - near), 0.0, 1.0);
  bool marked = (stencil & 2u) != 0u;
  return vec4(depth, marked ? depth : 1.0, depth, marked ? depth : 0.0);
#endif
}

void main() {
  ivec2 last = textureSize(Mcsm_DepthSource, 0) - 1;
  ivec2 base = ivec2(gl_FragCoord.xy) * 4;
  vec4 r = vec4(1.0, 1.0, 0.0, 0.0);
  for (int y = 0; y < 4; y++) {
    for (int x = 0; x < 4; x++) {
      vec4 v = source(min(base + ivec2(x, y), last));
      r = vec4(min(r.xy, v.xy), max(r.zw, v.zw));
    }
  }
  o0 = r;
}
