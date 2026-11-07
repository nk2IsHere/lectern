// What glows: the glow target, or what is bright past a threshold; stored with
// its peak in alpha, in 8-bit steps, so the blurs can keep the range.
void shaderMain() {
  float glow = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD0.xy).x * Camera.sBufferToExposedColor;
  vec3 c = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy).rgb * Camera.sBufferToExposedColor;
  float grey = dot(c, vec3(0.33333334));
  float bright = clamp(grey - Post.sBloomThreshold, 0.0, 1.0) * Post.sBloomIntensity;
  vec3 v = max(glow, bright) * c * 0.5;
  float peak = min(max(max(max(v.z, 0.000001), v.y), v.x), 1.0);
  peak = ceil(peak * 255.0) * 0.003921569;
  OUT(o0, vec4(v / peak, peak));
}
