// Five taps of 1 4 6 4 1, placed by the vertex stage.
void shaderMain() {
  vec4 sum = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.zw) * 0.25;
  sum += SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy) * 0.0625;
  sum += SAMPLE(Sampler_sPostInput0, IN_TEXCOORD2.xy) * 0.375;
  sum += SAMPLE(Sampler_sPostInput0, IN_TEXCOORD2.zw) * 0.25;
  sum += SAMPLE(Sampler_sPostInput0, IN_TEXCOORD4.xy) * 0.0625;
  OUT(o0, sum);
}
