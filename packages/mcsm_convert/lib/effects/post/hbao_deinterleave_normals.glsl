// The normals split as hbao_deinterleave_depth splits depth: the packed
// normals as stored, or rebuilt from depth, each cell's normal the cross of
// its shorter horizontal and shorter vertical step to a neighbour, packed
// as the G-buffer packs them.
// Features: HBAO_RECONSTRUCT_NORMALS HBAO_DEINTERLEAVED_2X HBAO_DEINTERLEAVED_4X
#if defined(HBAO_DEINTERLEAVED_4X)
#define CELL 4.0
#elif defined(HBAO_DEINTERLEAVED_2X)
#define CELL 2.0
#else
#define CELL 1.0
#endif

#ifdef HBAO_RECONSTRUCT_NORMALS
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

vec4 cellTap(vec2 cell, vec2 offset) { return tap(fma(cell, vec2(CELL), offset) + 0.5); }

void shaderMain() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO.sLayerRes_TexelSize.zw);
  OUT(o0, cellTap(cell, HBAO.sDeinterleaving_Offset00));
  OUT(o1, cellTap(cell, HBAO.sDeinterleaving_Offset10));
  OUT(o2, cellTap(cell, HBAO.sDeinterleaving_Offset01));
  OUT(o3, cellTap(cell, HBAO.sDeinterleaving_Offset11));
}
