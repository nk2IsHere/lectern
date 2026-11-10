// Five taps of 1 4 6 4 1, placed by the vertex stage. The glow's first pass
// weights each tap's colour by its alpha and leaves alpha zero; the outline's
// first blurs only alpha, keeping the centre tap's colour.
vec4 tap(vec2 uv) {
  vec4 t = SAMPLE(Sampler_sPostInput0, uv);
#if defined(GAUSSIAN_PREMULTIPLY) && PASS == 0
  t.rgb = t.a * t.rgb;
#endif
  return t;
}

void shaderMain() {
  vec4 sum = tap(IN_TEXCOORD0.zw) * 0.25;
  sum = fma(tap(IN_TEXCOORD0.xy), vec4(0.0625), sum);
  vec4 centre = tap(IN_TEXCOORD2.xy);
  sum = fma(centre, vec4(0.375), sum);
  sum = fma(tap(IN_TEXCOORD2.zw), vec4(0.25), sum);
  sum = fma(tap(IN_TEXCOORD4.xy), vec4(0.0625), sum);
#if defined(GAUSSIAN_ALPHA) && PASS == 0
  sum.rgb = centre.rgb;
#elif defined(GAUSSIAN_PREMULTIPLY) && PASS == 0
  sum.a = 0.0;
#endif
  OUT(o0, sum);
}
