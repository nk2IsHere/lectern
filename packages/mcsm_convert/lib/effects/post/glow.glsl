// The four glow levels back over the scene, each at twice its stored peak.
vec3 level(vec4 c) {
  return c.rgb * (c.a + c.a);
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 sum = level(SAMPLE(Sampler_sPostInput2, uv));
  sum += level(SAMPLE(Sampler_sPostInput1, uv));
  sum += level(SAMPLE(Sampler_sPostInput3, uv));
  sum += level(SAMPLE(Sampler_sPostInput4, uv));
  sum += SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor;
  OUT(o0, vec4(sum * Camera.sExposedColorToBuffer, 1.0));
}
