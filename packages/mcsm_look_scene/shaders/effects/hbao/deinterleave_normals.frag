#version 460 core
// vertex post/screen.vert
// FX_HBAO_DeinterleaveNormals of Minecraft2.exe: the normals split as
// deinterleave_depth splits depth, the packed normals as stored or, with
// RECONSTRUCT_NORMALS, rebuilt from depth. A rebuilt normal is the cross of
// the shorter horizontal and shorter vertical step to a neighbour, packed
// as the G-buffer packs them.
precision highp float;

// static RECONSTRUCT_NORMALS
#include "bodies/post.glsl"
#include "bodies/buffer_hbao.glsl"

layout(constant_id = 0) const float DEINTERLEAVE = 0.0; // values 0 1 2

#include "bodies/hbao_cells.glsl"

#if RECONSTRUCT_NORMALS
uniform texture2D Sampler_sLinearDepthMap;
uniform sampler s0;
#define Sampler_sLinearDepthMap_S s0
#else
uniform texture2D Sampler_sPostInput0;
uniform sampler s0;
#define Sampler_sPostInput0_S s0
#endif

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;
layout(location = 2) out vec4 o2;
layout(location = 3) out vec4 o3;

#if RECONSTRUCT_NORMALS
vec3 viewAt(vec2 uv) {
  float d = SAMPLE(Sampler_sLinearDepthMap, uv * HBAO.sTargetScale.xy).x * HBAO.sHBAODepthRange;
  return vec3(fma(uv, HBAO.sUVToView.xy, HBAO.sUVToView.zw) * d, d);
}

float lengthSquared(vec3 v) { return fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)); }

vec4 tap(vec2 pixel) {
  vec2 texel = HBAO.sFullRes_TexelSize.xy;
  vec3 centre = viewAt(pixel * texel);
  vec3 right = viewAt(fma(pixel, texel, vec2(texel.x, 0.0))) - centre;
  vec3 left = centre - viewAt(fma(pixel, texel, vec2(-texel.x, 0.0)));
  vec3 up = viewAt(fma(pixel, texel, vec2(0.0, texel.y))) - centre;
  vec3 down = centre - viewAt(fma(pixel, texel, vec2(0.0, -texel.y)));
  vec3 a = lengthSquared(right) < lengthSquared(left) ? right : left;
  vec3 b = lengthSquared(up) < lengthSquared(down) ? up : down;
  vec3 n = fma(a.yzx, b.zxy, -(a.zxy * b.yzx));
  n = inversesqrt(lengthSquared(n)) * n;
  return vec4(n.xy / sqrt(fma(n.z, -8.0, 8.0)) + 0.5, 0.0, 0.0);
}
#else
vec4 tap(vec2 pixel) {
  vec2 at = pixel * HBAO.sFullRes_TexelSize.xy * HBAO.sTargetScale.xy;
  return vec4(SAMPLE(Sampler_sPostInput0, at).xy, 0.0, 0.0);
}
#endif

vec4 cellTap(vec2 cell, vec2 offset) { return tap(fma(cell, vec2(cellSide()), offset) + 0.5); }

void main() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO.sLayerRes_TexelSize.zw);
  OUT(o0, cellTap(cell, HBAO.sDeinterleaving_Offset00));
  OUT(o1, cellTap(cell, HBAO.sDeinterleaving_Offset10));
  OUT(o2, cellTap(cell, HBAO.sDeinterleaving_Offset01));
  OUT(o3, cellTap(cell, HBAO.sDeinterleaving_Offset11));
}
