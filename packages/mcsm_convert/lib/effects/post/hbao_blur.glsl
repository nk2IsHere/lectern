// One axis of ambient occlusion's depth-aware blur: taps either side,
// weighted by distance and by how far their depth is from this pixel's;
// the width names how many and how far.
#ifdef HBAO_VERTICAL
#define AXIS(d) vec2(0.0, d)
#define STEP HBAO.sBlurScreenParams.w
#else
#define AXIS(d) vec2(d, 0.0)
#define STEP HBAO.sHBAOScreenParams.z
#endif

// Each tap's distance in steps and its distance falloff, one side's.
#if defined(HBAO_BLUR_NARROW)
#define TAPS 2
const float OFFSET[2] = float[2](1.0, 2.5);
const float FALLOFF[2] = float[2](0.5, 2.0);
#elif defined(HBAO_BLUR_WIDE)
#define TAPS 3
const float OFFSET[3] = float[3](1.0, 2.0, 3.5);
const float FALLOFF[3] = float[3](0.125, 0.5, 1.125);
#elif defined(HBAO_BLUR_EXTRA_WIDE)
#define TAPS 4
const float OFFSET[4] = float[4](1.0, 2.0, 3.5, 5.5);
const float FALLOFF[4] = float[4](0.08, 0.32, 0.71999997, 2.0);
#else
#define TAPS 2
const float OFFSET[2] = float[2](1.0, 2.5);
const float FALLOFF[2] = float[2](0.22222222, 0.8888889);
#endif

float weight(float depth, float centre, float falloff) {
  float d = (depth - centre) * HBAO.sProjectionParams.z * HBAO.sBlurSharpness;
  return exp2(fma(-d, d, -falloff));
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 c = SAMPLE_LOD(Sampler_sPostInput0, uv).xyw;
  float centre = fma(c.y, 0.003921569, c.x);
  float step = STEP - 1.0;
  float sum = c.z, total = 1.0;
  for (int side = 0; side < 2; side++) {
    for (int i = 0; i < TAPS; i++) {
      float at = side == 0 ? -(step * OFFSET[i]) : step * OFFSET[i];
      vec3 t = SAMPLE_LOD(Sampler_sPostInput0, uv + AXIS(at)).xyw;
      float w = weight(fma(t.y, 0.003921569, t.x), centre, FALLOFF[i]);
      sum = fma(w, t.z, sum);
      total += w;
    }
  }
#ifdef HBAO_VERTICAL
  // The last pass leaves occlusion, not visibility.
  OUT(o0, vec4(c.xy, 1.0, 1.0 - sum / total));
#else
  OUT(o0, vec4(c.xy, 1.0, sum / total));
#endif
}
