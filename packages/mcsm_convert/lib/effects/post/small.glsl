// Small passes, one per define.
#if defined(SMALL_RGBM)
// Colour packed as RGBM: the root of the colour over four, divided by its
// largest channel rounded up to an 8-bit step, which goes in alpha.
void shaderMain() {
  vec3 c = sqrt(max(SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy).rgb, vec3(0.0))) * 0.25;
  float m = ceil(min(max(max(max(c.z, 0.000001), c.y), c.x), 1.0) * 255.0) * 0.003921569;
  OUT(o0, vec4(c / vec3(m), m));
}
#elif defined(SMALL_STENCIL_RESTORE)
// Writes where the linear depth is negative, as the stencil it rebuilds.
void shaderMain() {
  if (SAMPLE(Sampler_sLinearDepthMap, IN_TEXCOORD0.xy).x >= 0.0) discard;
  OUT(o0, vec4(0.0));
}
#elif defined(SMALL_COMPOSITE_ALPHA)
// The second input over the first by its alpha, keeping the first's alpha.
void shaderMain() {
  vec4 over = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD0.xy), under = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy);
  OUT(o0, vec4(fma(vec3(over.w), over.rgb - under.rgb, under.rgb), under.w));
}
#elif defined(SMALL_MODULATED_SHADOW)
// The scene's shadow colour, by the modulated shadow's amount.
void shaderMain() {
  OUT(o0, vec4(Scene.sShadowColor, SAMPLE(Sampler_sEnvLightModulatedShadowMap, IN_TEXCOORD0.xy).x));
}
#endif
