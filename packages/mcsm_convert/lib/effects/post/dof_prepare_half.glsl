// Depth of field's input at half size.
void shaderMain() {
  OUT(o0, SAMPLE(Sampler_NewDepthOfField, IN_TEXCOORD0.xy));
}
