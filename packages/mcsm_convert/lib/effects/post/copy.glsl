// A plain copy; also a mip level's box filter and the HBAO atlas.
void shaderMain() {
  OUT(o0, SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy));
}
