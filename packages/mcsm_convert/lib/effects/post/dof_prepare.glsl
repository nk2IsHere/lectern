// The new depth of field's full-size input: the exposed colour, and in alpha
// the circle of confusion from the view depth against the sharp and blurry
// planes (behind the near sharp plane the far ramp, as the shipped shader
// orders its tests), around a half.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float z = -fma(SAMPLE(Sampler_sLinearDepthMap, uv).x, Post.sZRange, Post.sZNearClip);
  float far = Post.sDofFarSharpPlaneZ < z ? 0.0
      : (max(z, Post.sDofFarBlurryPlaneZ) - Post.sDofFarSharpPlaneZ) * Post.sDofFarScale;
  float near = (min(z, Post.sDofNearBlurryPlaneZ) - Post.sDofNearSharpPlaneZ) * Post.sDofNearScale;
  float confusion = Post.sDofNearSharpPlaneZ < z ? near : far;
  OUT(o0, vec4(SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor, fma(confusion, 0.5, 0.5)));
}
