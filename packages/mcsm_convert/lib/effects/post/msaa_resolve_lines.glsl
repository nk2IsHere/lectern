// The line pass's multisampled target resolved: the mean of its samples
// (one channel to four), the coverage channel kept in alpha and the colour
// premultiplied by it. MSAA_SAMPLES and MSAA_CHANNELS name the variant.
#if MSAA_CHANNELS == 1
#define LANES x
#define COVERAGE(m) m.x
#define COLOUR(m) m.xxx
#elif MSAA_CHANNELS == 2
#define LANES xy
#define COVERAGE(m) m.y
#define COLOUR(m) m.xyx
#elif MSAA_CHANNELS == 3
#define LANES xyz
#define COVERAGE(m) m.x
#define COLOUR(m) m.xyz
#else
#define LANES xyzw
#define COVERAGE(m) m.w
#define COLOUR(m) m.xyz
#endif

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec4 m = vec4(0.0);
#if MSAA_SAMPLES == 1
  m.LANES = SAMPLE(Sampler_sPostInput0, uv).LANES;
#else
  ivec2 at = ivec2((vec2(1.0) / Camera.sBackbufferParams.xy) * uv);
  for (int s = 0; s < MSAA_SAMPLES; s++) m.LANES += texelFetch(Sampler_sPostInput0, at, s).LANES;
  m.LANES *= 1.0 / float(MSAA_SAMPLES);
#endif
  OUT(o0, vec4(COVERAGE(m) * COLOUR(m), COVERAGE(m)));
}
