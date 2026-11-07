// Four of a 4 × 4 block's cells of linear depth, each to its own quarter-size
// target; the frame's offsets pick which four.
float tap(vec2 cell, vec2 offset) {
  vec2 at = (cell * 4.0 + offset + 0.5) * HBAO.sFullRes_TexelSize.xy * HBAO.sTargetScale.xy;
  return SAMPLE(Sampler_sLinearDepthMap, at).x;
}

void shaderMain() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO.sLayerRes_TexelSize.zw);
  OUT(o0, vec4(tap(cell, HBAO.sDeinterleaving_Offset00)));
  OUT(o1, vec4(tap(cell, HBAO.sDeinterleaving_Offset10)));
  OUT(o2, vec4(tap(cell, HBAO.sDeinterleaving_Offset01)));
  OUT(o3, vec4(tap(cell, HBAO.sDeinterleaving_Offset11)));
}
