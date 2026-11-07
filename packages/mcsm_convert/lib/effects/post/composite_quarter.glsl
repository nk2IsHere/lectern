// The quarter-size layer over the scene, by its alpha.
void shaderMain() {
  vec3 scene = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy).rgb * Camera.sBufferToExposedColor;
  vec4 layer = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD0.xy);
  OUT(o0, vec4((scene * layer.a + layer.rgb) * Camera.sExposedColorToBuffer, 1.0));
}
