// The shadow occlusion's depth-aware blur, horizontal then vertical by pass:
// four taps at 3 and 6 filter steps either side, each weighted down by its
// difference in depth and in its own depth channel.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float depth = SAMPLE(Sampler_sLinearDepthMap, uv).x;
#if PASS == 0
  vec2 axis = vec2(min(Camera.sCameraFilterSize.x / depth, Camera.sBackbufferParams.x), 0.0);
#else
  vec2 axis = vec2(0.0, min(Camera.sCameraFilterSize.y / depth, Camera.sBackbufferParams.y));
#endif
  vec4 t0 = SAMPLE(Sampler_sPostInput0, uv - 6.0 * axis), t1 = SAMPLE(Sampler_sPostInput0, uv - 3.0 * axis);
  vec4 t2 = SAMPLE(Sampler_sPostInput0, uv + 3.0 * axis), t3 = SAMPLE(Sampler_sPostInput0, uv + 6.0 * axis);
  vec4 d = vec4(depth) - vec4(fma(t0.y, 0.003921569, t0.x), fma(t1.y, 0.003921569, t1.x),
                              fma(t2.y, 0.003921569, t2.x), fma(t3.y, 0.003921569, t3.x));
  vec4 centre = SAMPLE(Sampler_sPostInput0, uv);
  vec4 w = fma(-abs(vec4(centre.z) - vec4(t0.z, t1.z, t2.z, t3.z)), vec4(2.0), vec4(1.0));
  w = max(fma(-abs(d), vec4(8000.0), w), vec4(0.0));
  float sum = fma(t3.w, w.w, fma(t2.w, w.z, fma(t1.w, w.y, fma(t0.w, w.x, centre.w))));
  float total = fma(w.w, 1.0, fma(w.z, 1.0, fma(w.y, 1.0, w.x * 1.0))) + 1.0;
  OUT(o0, vec4(centre.rgb, sum / total));
}
