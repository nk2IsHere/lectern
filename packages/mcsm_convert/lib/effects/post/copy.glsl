// A plain copy; also a mip level's box filter and the HBAO atlas.
// Features: HBAO_RECONSTRUCT_NORMALS HBAO_DEINTERLEAVED_2X HBAO_DEINTERLEAVED_4X
void shaderMain() {
  OUT(o0, SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy));
}
