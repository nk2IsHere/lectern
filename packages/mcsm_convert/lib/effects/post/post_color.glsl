// The last colour pass: depth of field's composite, a tonemap of two rational
// segments, and a tint by a vignette-weighted amount. Alpha keeps the
// luminance's root for the anti-aliasing pass's edges.
const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

#ifdef POST_NEW_DEPTH_OF_FIELD
// A B-spline bicubic in four bilinear taps.
struct Bicubic {
  vec2 near, far, nearWeight, farWeight;
};

Bicubic bicubic(vec2 uv, vec2 size) {
  vec2 base = floor(uv * size - 0.5);
  vec2 f = uv * size - (base + 0.5);
  vec2 f2 = f * f;
  vec2 w0 = f2 - (f * f2 + f) * 0.5;
  vec2 w1 = f * f2 * 1.5 - f2 * 2.5 + 1.0;
  vec2 w3 = (f * f2 - f2) * 0.5;
  Bicubic b;
  b.nearWeight = w1 + w0;
  b.farWeight = 1.0 - w0 - w1;
  b.near = (base + w1 / b.nearWeight - 0.5) / size;
  b.far = (base + w3 / b.farWeight + 1.5) / size;
  return b;
}

#define BICUBIC(name, b) \
  (SAMPLE(name, b.near) * (b.nearWeight.x * b.nearWeight.y) + \
   SAMPLE(name, vec2(b.far.x, b.near.y)) * (b.farWeight.x * b.nearWeight.y) + \
   SAMPLE(name, vec2(b.near.x, b.far.y)) * (b.nearWeight.x * b.farWeight.y) + \
   SAMPLE(name, b.far) * (b.farWeight.x * b.farWeight.y))

vec3 depthOfField(vec2 uv, vec3 scene) {
  float stored = SAMPLE(Sampler_NewDepthOfField, uv).w;
  Bicubic f = bicubic(uv, vec2(textureSize(Sampler_NewDofFarV1x, 0)));
  vec3 far = BICUBIC(Sampler_NewDofFarV1x, f).rgb;
  Bicubic n = bicubic(uv, vec2(textureSize(Sampler_NewDofNearV, 0)));
  vec4 near = BICUBIC(Sampler_NewDofNearV, n);

  float confusion = stored * 2.0 - 1.0;
  float amount = confusion < 0.0
      ? clamp(confusion * Post.sDofFarRadiusRescale, -1.0, 1.0) * min(Post.sDepthOfFieldFarMax, 0.05) * 20.0
      : confusion * min(Post.sDepthOfFieldNearMax, 0.05) * 20.0;
  amount = clamp(amount + amount, -1.0, 1.0);

  float cover = clamp(near.a * Post.sDofCoverageBoost, 0.0, 1.0) * min(Post.sDepthOfFieldNearMax, 0.05);
  vec3 layer = near.rgb * (cover * 20.0 / max(near.a, 0.001));
  layer += (1.0 - Post.sDepthOfFieldNearMax) * max(amount, 0.0) * (scene * near.a - layer);
  return (abs(amount) * (far - scene) + scene) * (1.0 - cover * 20.0) + layer;
}
#endif

#ifdef POST_TONEMAP
vec3 tonemap(vec3 c) {
  vec3 upper = vec3(greaterThanEqual(c, vec3(Post.sTonemapCutoff)));
  vec3 a = Post.sTonemapShoulderCoeff.x * upper + Post.sTonemapToeCoeff.x, b = Post.sTonemapShoulderCoeff.y * upper + Post.sTonemapToeCoeff.y;
  vec3 d = Post.sTonemapShoulderCoeff.z * upper + Post.sTonemapToeCoeff.z, e = Post.sTonemapShoulderCoeff.w * upper + Post.sTonemapToeCoeff.w;
  return (c * a + b) / max(c * d + e, vec3(0.0001));
}
#endif

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 p = uv * 2.0 - 1.0;
  float vignette = min(exp2(log2(dot(p, p) * 0.5) * Post.sVignetteFalloff), 1.0);
  float amount = (vignette * Post.sVignetteRange + Post.sVignetteStart) * Post.sVignetteTint.w;
  vec3 c = SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor;
#ifdef POST_NEW_DEPTH_OF_FIELD
  c = depthOfField(uv, c);
#endif
  float luminance = dot(c, LUMINANCE);
#ifdef POST_TONEMAP
  c = tonemap(min(c, vec3(Post.sTonemapWhitePoint)));
#endif
  vec3 graded = amount * (Post.sVignetteTint.xyz * luminance - c) + c;
  OUT(o0, vec4(graded, sqrt(dot(graded, LUMINANCE))));
}
