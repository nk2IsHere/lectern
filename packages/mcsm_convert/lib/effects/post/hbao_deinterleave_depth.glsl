// Four of a 4 × 4 block's cells of linear depth, each to its own quarter-size
// target; the frame's offsets pick which four.
float tap(vec2 cell, vec2 offset) {
  vec2 at = (cell * 4.0 + offset + 0.5) * HBAO(3).xy * HBAO(2).xy;
  return SAMPLE(Sampler_sLinearDepthMap, at).x;
}

void shaderMain() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO(4).zw);
  OUT(o0, vec4(tap(cell, HBAO(9).xy)));
  OUT(o1, vec4(tap(cell, HBAO(9).zw)));
  OUT(o2, vec4(tap(cell, HBAO(10).xy)));
  OUT(o3, vec4(tap(cell, HBAO(10).zw)));
}
