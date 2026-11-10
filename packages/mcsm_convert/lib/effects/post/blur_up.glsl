// The outline's mask upsampled: the colour of the pixel, and the mean of
// five taps' alpha from each of two inputs.
void shaderMain() {
  vec4 here = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy);
  float a = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD1.xy).w * 0.25;
  a = fma(here.w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput0, IN_TEXCOORD2.xy).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput0, IN_TEXCOORD3.xy).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput0, IN_TEXCOORD4.xy).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput1, IN_TEXCOORD0.xy).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput1, IN_TEXCOORD1.zw).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput1, IN_TEXCOORD2.zw).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput1, IN_TEXCOORD3.zw).w, 0.25, a);
  a = fma(SAMPLE(Sampler_sPostInput1, IN_TEXCOORD4.zw).w, 0.25, a);
  OUT(o0, vec4(here.rgb, a));
}
