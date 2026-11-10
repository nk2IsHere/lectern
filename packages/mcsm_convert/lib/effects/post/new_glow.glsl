// The new glow's present: the three blurred levels, each by twice its
// alpha, over the exposed scene, back to the buffer's range.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec4 a = SAMPLE(Sampler_sPostInput2, uv);
  vec3 sum = (a.w + a.w) * a.rgb;
  vec4 b = SAMPLE(Sampler_sPostInput1, uv);
  sum = fma(b.rgb, vec3(b.w + b.w), sum);
  vec4 c = SAMPLE(Sampler_sPostInput3, uv);
  sum = fma(c.rgb, vec3(c.w + c.w), sum);
  sum = fma(SAMPLE(Sampler_sPostInput0, uv).rgb, vec3(Camera.sBufferToExposedColor), sum);
  OUT(o0, vec4(sum * Camera.sExposedColorToBuffer, 1.0));
}
