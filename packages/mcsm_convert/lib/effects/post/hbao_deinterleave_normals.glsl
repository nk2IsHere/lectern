// The packed normals, split as hbao_deinterleave_depth splits depth.
vec4 tap(vec2 cell, vec2 offset) {
  vec2 at = (cell * 4.0 + offset + 0.5) * HBAO.sFullRes_TexelSize.xy * HBAO.sTargetScale.xy;
  return vec4(SAMPLE(Sampler_sPostInput0, at).xy, 0.0, 0.0);
}

void shaderMain() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO.sLayerRes_TexelSize.zw);
  OUT(o0, tap(cell, HBAO.sDeinterleaving_Offset00));
  OUT(o1, tap(cell, HBAO.sDeinterleaving_Offset10));
  OUT(o2, tap(cell, HBAO.sDeinterleaving_Offset01));
  OUT(o3, tap(cell, HBAO.sDeinterleaving_Offset11));
}
