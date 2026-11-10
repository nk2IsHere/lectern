// One axis of the new glow's Gaussian: 2R + 1 taps a scaled pixel apart,
// weighted by the frame's Gaussian rows (the centre's first); each glow
// level's effect has its own radius.
#ifdef GLOW_VERTICAL
#define AXIS(k) vec2(0.0, k)
#else
#define AXIS(k) vec2(k, 0.0)
#endif

float gaussianWeight(int i) {
  vec4 rows[5] = vec4[5](Gaussian.sGaussianRow0, Gaussian.sGaussianRow1, Gaussian.sGaussianRow2,
                         Gaussian.sGaussianRow3, Gaussian.sGaussianRow4);
  return rows[i >> 2][i & 3];
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 step = Camera.sBackbufferParams.xy * Post.sDofResolutionFraction;
  vec4 sum = vec4(0.0);
  for (int k = -GLOW_RADIUS; k <= GLOW_RADIUS; k++) {
    vec4 t = SAMPLE_LOD(Sampler_sPostInput0, fma(step, AXIS(float(k)), uv));
    sum = fma(t, vec4(gaussianWeight(abs(k))), sum);
  }
  OUT(o0, sum);
}
