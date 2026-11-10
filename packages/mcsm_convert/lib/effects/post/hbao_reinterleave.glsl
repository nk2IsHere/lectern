// The deinterleaved results back into one picture: each pixel reads its
// layer's cell (layers of 2 or 4 pixels a side), or the one layer as it is.
// Features: HBAO_RECONSTRUCT_NORMALS HBAO_DEINTERLEAVED_2X HBAO_DEINTERLEAVED_4X
#if defined(HBAO_DEINTERLEAVED_4X)
#define CELL 4.0
#elif defined(HBAO_DEINTERLEAVED_2X)
#define CELL 2.0
#endif

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
#ifdef CELL
  vec2 p = floor(uv * HBAO.sFullRes_TexelSize.zw) * (1.0 / CELL);
  vec2 cellPart = mix(-fract(abs(p)), fract(abs(p)), greaterThanEqual(p, -p));
  vec2 at = fma(cellPart * HBAO.sLayerRes_TexelSize.zw, vec2(CELL), floor(uv * HBAO.sLayerRes_TexelSize.zw)) + 0.5;
#else
  vec2 at = floor(uv * HBAO.sLayerRes_TexelSize.zw) + 0.5;
#endif
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, at * HBAO.sFullRes_TexelSize.xy));
}
