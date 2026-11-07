// Contrast, brightness and gamma on the way to the back buffer.
void shaderMain() {
  vec4 c = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy);
  vec3 graded = clamp(c.rgb * Scene.sGlobalLevelScalar + Scene.sGlobalLevelAdder, 0.0, 1.0);
  OUT(o0, vec4(exp2(log2(graded) * Scene.sGlobalLevelIntensity), c.a));
}
