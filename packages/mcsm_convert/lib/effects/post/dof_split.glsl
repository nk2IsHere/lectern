// The depth of field's blurs as separate near and far passes (the combined
// passes are dof_blur.glsl and dof_blur_v.glsl): the near field premultiplied
// by its coverage then blurred, the far field kept to what is at least as
// blurred as this pixel, each over its own radius.
#ifdef DOF_VERTICAL
#define AXIS(k) vec2(0.0, k * Camera.sBackbufferParams.y * Post.sDofResolutionFraction)
#else
#define AXIS(k) vec2(k * Camera.sBackbufferParams.x * Post.sDofResolutionFraction, 0.0)
#endif

float gaussian(float i, float twiceVariance, float scale) {
  return scale * exp2(-(abs(i) * abs(i)) / twiceVariance * 1.442695);
}

#ifndef DOF_NEAR
// The far pass's input: the horizontal pass's result, or the prepared half.
vec4 farTap(vec2 at, bool lod) {
#ifdef DOF_VERTICAL
  return lod ? SAMPLE_LOD(Sampler_NewDofFarH1x, at) : SAMPLE(Sampler_NewDofFarH1x, at);
#else
  return lod ? SAMPLE_LOD(Sampler_NewDepthOfFieldHalf, at) : SAMPLE(Sampler_NewDepthOfFieldHalf, at);
#endif
}
#endif

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float maxCoc = Post.sDofMaxCocRadiusPixels;
#ifdef DOF_NEAR
  float nearRadius = Post.sDofNearBlurRadiusPixels;
  float scale = inversesqrt(nearRadius * 6.28318);
  vec4 sum = vec4(0.0);
  for (float i = -nearRadius; i <= nearRadius; i += 1.0) {
#ifdef DOF_VERTICAL
    vec4 tap = SAMPLE_LOD(Sampler_NewDofNearH, uv + AXIS(i));
#else
    vec4 t = SAMPLE_LOD(Sampler_NewDepthOfFieldHalf, uv + AXIS(i));
    float alpha = clamp(fma(t.w, 2.0, -1.0) * maxCoc * (nearRadius / maxCoc) * Post.sDofInvNearBlurRadiusPixels * 4.0, 0.0, 1.0);
    vec4 tap = vec4(t.rgb * alpha, alpha);
#endif
    sum = fma(tap, vec4(gaussian(i, nearRadius + nearRadius, scale)), sum);
  }
  OUT(o0, sum);
#else
  float farRadius = Post.sDofFarBlurRadius;
  float stored = farTap(uv, false).w;
  float confusion = fma(stored, 2.0, -1.0);
  float farScale = farRadius / maxCoc;
#ifdef DOF_VERTICAL
  // The vertical pass scales by the far radius where the horizontal one
  // scales by the largest circle, as the shipped shaders do.
  float unit = farRadius;
#else
  float unit = maxCoc;
#endif
  float own = clamp(farScale * (confusion * unit) * 4.0, 0.0, 1.0);
  float sigma = max((abs(confusion) + 0.0001) * (farRadius * 0.33333334), 1.0);
  sigma = sigma * sigma;
  float scale = inversesqrt(sigma * 6.28318);
  vec3 sum = vec3(0.0);
  float total = 0.0;
  for (float i = -farRadius; i <= farRadius; i += 1.0) {
    vec4 tap = farTap(uv + AXIS(i), true);
    float theirs = fma(tap.w, 2.0, -1.0);
    float common_ = min(abs(confusion), abs(theirs)) * gaussian(i, sigma + sigma, scale);
    common_ = 0.25 >= farScale * (theirs * unit) ? common_ : 0.0;
    float w = fma(own, 1.0 - common_, common_);
    total += w;
    sum = fma(tap.rgb, vec3(w), sum);
  }
  OUT(o0, vec4(sum / vec3(max(total, 0.0001)), stored));
#endif
}
