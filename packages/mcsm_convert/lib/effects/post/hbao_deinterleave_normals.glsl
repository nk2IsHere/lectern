// The packed normals, split as hbao_deinterleave_depth splits depth.
vec4 tap(vec2 cell, vec2 offset) {
  vec2 at = (cell * 4.0 + offset + 0.5) * HBAO(3).xy * HBAO(2).xy;
  return vec4(SAMPLE(Sampler_sPostInput0, at).xy, 0.0, 0.0);
}

void shaderMain() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO(4).zw);
  OUT(o0, tap(cell, HBAO(9).xy));
  OUT(o1, tap(cell, HBAO(9).zw));
  OUT(o2, tap(cell, HBAO(10).xy));
  OUT(o3, tap(cell, HBAO(10).zw));
}
