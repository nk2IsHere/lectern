// The old depth of field's input: the exposed colour, and in alpha how far
// the pixel lies behind the far plane (up from a half) or in front of the
// near one (down from a half), each over its ramp.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float d = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  float near = (Post.sDepthOfFieldNear - min(d, Post.sDepthOfFieldNear)) * Post.sDepthOfFieldNearRamp;
  float far = clamp((max(d, Post.sDepthOfFieldFar) - Post.sDepthOfFieldFar) * Post.sDepthOfFieldFarRamp, 0.0, 1.0) * 0.5;
  bool inFront = 0.0 < near;
  float blur = fma((inFront ? 1.0 : 0.0) * clamp(near, 0.0, 1.0), -0.5, inFront ? 0.0 : far);
  OUT(o0, vec4(SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor, blur + 0.5));
}
