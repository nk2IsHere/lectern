// The last colour pass: depth of field's composite (the old three-level blur
// or the new near and far layers, with bokeh), the tonemaps (per channel,
// then one curve for all, or an intensity-scaled or linear one, each with a
// far curve blended in by depth), a tint by a vignette-weighted amount, the
// radial blur and the levels. Alpha keeps the luminance's root for the
// anti-aliasing pass's edges.
// Features: POST_LEVELS POST_RADIAL_BLUR POST_TONEMAP POST_TONEMAP_INTENSITY POST_TONEMAP_FILMIC POST_TONEMAP_RGB POST_TONEMAP_DOF POST_VIGNETTE_TINT POST_DEPTH_OF_FIELD_1X POST_DEPTH_OF_FIELD_2X POST_DEPTH_OF_FIELD_3X POST_NEW_DEPTH_OF_FIELD POST_NEW_DEPTH_OF_FIELD_MEDIUM_QUALITY POST_BOKEH
const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

float luminance(vec3 c) { return fma(c.b, 0.11, fma(c.g, 0.59, c.r * 0.3)); }

vec3 exposed(vec3 c) { return c * Camera.sBufferToExposedColor; }

#if defined(POST_DEPTH_OF_FIELD_1X) || defined(POST_DEPTH_OF_FIELD_2X) || defined(POST_DEPTH_OF_FIELD_3X)
// The old depth of field: how far a pixel lies in front of the near plane or
// behind the far one, each over its ramp and capped, picks a blend toward
// one, two or three blurred copies.
vec3 oldDepthOfField(vec2 uv, vec3 raw) {
  float d = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  float near = clamp((Post.sDepthOfFieldNear - min(d, Post.sDepthOfFieldNear)) * Post.sDepthOfFieldNearRamp, 0.0, 1.0);
  float far = clamp((max(d, Post.sDepthOfFieldFar) - Post.sDepthOfFieldFar) * Post.sDepthOfFieldFarRamp, 0.0, 1.0);
  float farAmount = (far > 0.0 ? 1.0 : 0.0) * min(far, Post.sDepthOfFieldFarMax);
  vec3 scene = exposed(raw);
  vec3 blur1 = SAMPLE(Sampler_sDofBlur1xMap, uv).rgb;
#ifdef POST_DEPTH_OF_FIELD_1X
  float nearAmount = (near > 0.0 ? 1.0 : 0.0) * min(near, Post.sDepthOfFieldNearMax);
  float t = max(max(nearAmount, farAmount), 0.0) * 3.0;
  return fma(vec3(t), fma(-raw, vec3(Camera.sBufferToExposedColor), blur1), scene);
#else
  // Near coverage from the half-blurred copy's alpha at four taps around
  // the pixel: how far into the near blur its neighbours are.
  vec4 a = vec4(SAMPLE(Sampler_sDofBlur2xMap, IN_TEXCOORD1.xy).w, SAMPLE(Sampler_sDofBlur2xMap, IN_TEXCOORD1.zw).w,
                SAMPLE(Sampler_sDofBlur2xMap, IN_TEXCOORD2.xy).w, SAMPLE(Sampler_sDofBlur2xMap, IN_TEXCOORD2.zw).w);
  vec4 under = vec4(lessThan(a, vec4(0.49)));
  vec4 s = clamp(-fma(a, vec4(2.0), vec4(-1.0)), 0.0, 1.0);
  vec2 m2 = max(s.yw, s.xz);
  float spread = max(m2.y, m2.x) * 0.8;
  float count = fma(under.w, 1.0, fma(under.z, 1.0, fma(under.y, 1.0, under.x * 1.0)));
  float nearAmount = min(max(spread, near), Post.sDepthOfFieldNearMax)
      * min((near > 0.0 ? 1.0 : 0.0) + count, 1.0);
  float t = max(max(nearAmount, farAmount), 0.0);
  vec2 k = (vec2(t) + vec2(-0.33, -0.66)) * vec2(3.0);
  vec3 blur2 = SAMPLE(Sampler_sDofBlur2xMap, uv).rgb;
#ifdef POST_DEPTH_OF_FIELD_3X
  vec3 high = fma(vec3(k.y), SAMPLE(Sampler_sDofBlur3xMap, uv).rgb - blur2, blur2);
#else
  vec3 high = fma(vec3(k.y), -blur2, blur2);
#endif
  vec3 middle = fma(vec3(k.x), blur2 - blur1, blur1);
  vec3 blurred = t < 0.66 ? middle : high;
  vec3 low = fma(vec3(t * 3.0), fma(-raw, vec3(Camera.sBufferToExposedColor), blur1), scene);
  return t >= 0.33 ? blurred : low;
#endif
}
#endif

#ifdef POST_NEW_DEPTH_OF_FIELD
#ifdef POST_NEW_DEPTH_OF_FIELD_MEDIUM_QUALITY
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
#endif

vec3 depthOfField(vec2 uv, vec3 scene) {
  float stored = SAMPLE(Sampler_NewDepthOfField, uv).w;
#ifdef POST_NEW_DEPTH_OF_FIELD_MEDIUM_QUALITY
  Bicubic f = bicubic(uv, vec2(textureSize(Sampler_NewDofFarV1x, 0)));
  vec3 far = BICUBIC(Sampler_NewDofFarV1x, f).rgb;
  Bicubic n = bicubic(uv, vec2(textureSize(Sampler_NewDofNearV, 0)));
  vec4 near = BICUBIC(Sampler_NewDofNearV, n);
#else
  vec3 far = SAMPLE(Sampler_NewDofFarV1x, uv).rgb;
  vec4 near = SAMPLE(Sampler_NewDofNearV, uv);
#endif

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

#ifdef POST_TONEMAP_DOF
// How far behind the brush's far plane a pixel lies, over its ramp: the
// weight of the far tonemap.
float farTonemapWeight(vec2 uv) {
  float d = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  return clamp((max(d, Brush.sBrushFar) - Brush.sBrushFar) * Brush.sBrushFarRamp, 0.0, 1.0);
}
#endif

// Two rational segments split where [at] reaches a cutoff; the shoulder's
// coefficients are added to the toe's above it.
vec3 rational(vec3 c, vec3 at, vec3 cutoff, vec4 toe[4], vec4 shoulder[4]) {
  vec3 upper = vec3(greaterThanEqual(at, cutoff));
  vec3 d = fma(shoulder[2].xyz, upper, toe[2].xyz), e = fma(shoulder[3].xyz, upper, toe[3].xyz);
  vec3 a = fma(shoulder[0].xyz, upper, toe[0].xyz), b = fma(shoulder[1].xyz, upper, toe[1].xyz);
  return fma(c, a, b) / max(fma(c, d, e), vec3(0.0001));
}

#ifdef POST_TONEMAP_RGB
vec3 tonemapRgb(vec3 c, vec2 uv) {
  vec3 white = min(c, Post.sTonemapRGBWhitePoint);
  vec3 near = rational(white, white, Post.sTonemapRGBCutoffs.xyz,
                       Post.sTonemapRGBToeCoeffs, Post.sTonemapRGBShoulderCoeffs);
#ifdef POST_TONEMAP_DOF
  // The far curve picks its segment by the colour before its white point.
  vec3 far = rational(min(c, Post.sTonemapRGBFarWhitePoint), c, Post.sTonemapRGBFarCutoffs.xyz,
                      Post.sTonemapRGBFarToeCoeffs, Post.sTonemapRGBFarShoulderCoeffs);
  near = fma(vec3(farTonemapWeight(uv)), far - near, near);
#endif
  return near;
}
#endif

#if defined(POST_TONEMAP) && defined(POST_TONEMAP_FILMIC)
// The single curve's coefficients, one lane each, as four-row sets.
vec3 filmic(vec3 c, float white, float cutoff, vec4 toe, vec4 shoulder) {
  vec4 t[4] = vec4[4](vec4(toe.x), vec4(toe.y), vec4(toe.z), vec4(toe.w));
  vec4 s[4] = vec4[4](vec4(shoulder.x), vec4(shoulder.y), vec4(shoulder.z), vec4(shoulder.w));
  vec3 w = min(c, vec3(white));
  return rational(w, w, vec3(cutoff), t, s);
}
#endif

// The one-curve stages, after the per-channel one.
vec3 tonemap(vec3 c, vec2 uv) {
#if defined(POST_TONEMAP) && defined(POST_TONEMAP_FILMIC)
  vec3 near = filmic(c, Post.sTonemapWhitePoint, Post.sTonemapCutoff, Post.sTonemapToeCoeff, Post.sTonemapShoulderCoeff);
#ifdef POST_TONEMAP_DOF
  vec3 far = filmic(c, Post.sTonemapFarWhitePoint, Post.sTonemapFarCutoff, Post.sTonemapFarToeCoeff, Post.sTonemapFarShoulderCoeff);
  near = fma(vec3(farTonemapWeight(uv)), far - near, near);
#endif
  c = near;
#elif defined(POST_TONEMAP) && defined(POST_TONEMAP_INTENSITY)
  // Scaled by one over the luminance plus a bias.
  float l = luminance(c);
  c = (1.0 / (l + Post.sTonemapParams.w)) * fma(c, Post.sTonemapParams.xxx, Post.sTonemapParams.yyy);
#elif defined(POST_TONEMAP)
  c = fma(c, Post.sTonemapParams.www, Post.sTonemapParams.xyz);
#endif
  return c;
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 raw = SAMPLE(Sampler_sPostInput0, uv).rgb;
#if defined(POST_DEPTH_OF_FIELD_1X) || defined(POST_DEPTH_OF_FIELD_2X) || defined(POST_DEPTH_OF_FIELD_3X)
  vec3 c = oldDepthOfField(uv, raw);
#elif defined(POST_NEW_DEPTH_OF_FIELD)
  vec3 c = depthOfField(uv, exposed(raw));
#else
  vec3 c = exposed(raw);
#endif
#ifdef POST_BOKEH
  c = c + SAMPLE(Sampler_Bokeh, uv).rgb;
#endif
#ifdef POST_TONEMAP_RGB
  c = tonemapRgb(c, uv);
#endif
  float lum = luminance(c);
  c = tonemap(c, uv);
#if defined(POST_VIGNETTE_TINT) || defined(POST_RADIAL_BLUR)
  vec2 p = fma(uv, vec2(2.0), vec2(-1.0));
  float r2 = fma(p.y, p.y, p.x * p.x);
#endif
#ifdef POST_VIGNETTE_TINT
  float vignette = min(exp2(log2(r2 * 0.5) * Post.sVignetteFalloff), 1.0);
  float amount = fma(vignette, Post.sVignetteRange, Post.sVignetteStart) * Post.sVignetteTint.w;
  c = fma(vec3(amount), fma(Post.sVignetteTint.xyz, vec3(lum), -c), c);
#endif
#ifdef POST_RADIAL_BLUR
  float blur = clamp((sqrt(r2) - Post.sRadialBlurInRadius) * Post.sRadialBlurInvDeltaRadius, 0.0, 1.0)
      * Post.sRadialBlurIntensity;
  c = fma(vec3(blur), fma(SAMPLE(Sampler_sPostInput1, uv).rgb, vec3(Camera.sBufferToExposedColor), -c), c);
#endif
#ifdef POST_LEVELS
  c = exp2(log2(clamp(fma(c, vec3(Post.sLevelScalar), vec3(Post.sLevelAdder)), 0.0, 1.0)) * Post.sLevelIntensity);
#endif
  OUT(o0, vec4(c, sqrt(luminance(c))));
}
