// The farthest of four depth taps; device or linear depth, by what is bound.
#ifdef Sampler_sLinearDepthMap_S
#define TAP(uv) SAMPLE(Sampler_sLinearDepthMap, uv).x
#else
#define TAP(uv) SAMPLE(Sampler_sDepthBufferMap, uv).x
#endif

void shaderMain() {
  float a = TAP(IN_TEXCOORD2.xy);
  float b = TAP(IN_TEXCOORD2.zw);
  float c = TAP(IN_TEXCOORD0.zw);
  float d = TAP(IN_TEXCOORD0.xy);
  OUT(o0, vec4(max(max(max(b, a), c), d)));
}
