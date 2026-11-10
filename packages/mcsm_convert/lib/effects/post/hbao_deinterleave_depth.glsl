// Four of a block's cells of linear depth (1, 2 or 4 pixels a side), each to
// its own target; the frame's offsets pick which four.
// Features: HBAO_DEINTERLEAVED_2X HBAO_DEINTERLEAVED_4X
#if defined(HBAO_DEINTERLEAVED_4X)
#define CELL 4.0
#elif defined(HBAO_DEINTERLEAVED_2X)
#define CELL 2.0
#else
#define CELL 1.0
#endif

float tap(vec2 cell, vec2 offset) {
  vec2 at = (fma(cell, vec2(CELL), offset) + 0.5) * HBAO.sFullRes_TexelSize.xy * HBAO.sTargetScale.xy;
  return SAMPLE(Sampler_sLinearDepthMap, at).x;
}

void shaderMain() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO.sLayerRes_TexelSize.zw);
  OUT(o0, vec4(tap(cell, HBAO.sDeinterleaving_Offset00)));
  OUT(o1, vec4(tap(cell, HBAO.sDeinterleaving_Offset10)));
  OUT(o2, vec4(tap(cell, HBAO.sDeinterleaving_Offset01)));
  OUT(o3, vec4(tap(cell, HBAO.sDeinterleaving_Offset11)));
}
