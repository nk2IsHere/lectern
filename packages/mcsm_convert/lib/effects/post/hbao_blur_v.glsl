#define HBAO_VERTICAL
// One axis of ambient occlusion's depth-aware blur: four taps weighted by
// distance and by how far their depth is from this pixel's.
#ifdef HBAO_VERTICAL
#define AXIS(d) vec2(0.0, d)
#define STEP HBAO.sBlurScreenParams.w
#else
#define AXIS(d) vec2(d, 0.0)
#define STEP HBAO.sHBAOScreenParams.z
#endif

float weight(float depth, float centre, float falloff) {
  float d = (depth - centre) * HBAO.sProjectionParams.z * HBAO.sBlurSharpness;
  return exp2(-d * d - falloff);
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 c = SAMPLE_LOD(Sampler_sPostInput0, uv).xyw;
  float centre = c.y * 0.003921569 + c.x;
  float step = STEP - 1.0;
  float sum = c.z, total = 1.0;
  float[4] offset = float[4](-step, step * -2.5, step, step * 2.5);
  float[4] falloff = float[4](0.22222222, 0.8888889, 0.22222222, 0.8888889);
  for (int i = 0; i < 4; i++) {
    vec3 t = SAMPLE_LOD(Sampler_sPostInput0, uv + AXIS(offset[i])).xyw;
    float w = weight(t.y * 0.003921569 + t.x, centre, falloff[i]);
    sum += w * t.z;
    total += w;
  }
#ifdef HBAO_VERTICAL
  // The last pass leaves occlusion, not visibility.
  OUT(o0, vec4(c.xy, 1.0, 1.0 - sum / total));
#else
  OUT(o0, vec4(c.xy, 1.0, sum / total));
#endif
}
