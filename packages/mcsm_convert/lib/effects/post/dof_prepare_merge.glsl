// Scene colour with its circle of confusion in alpha, from the nearer of the
// opaque depth and the transparent layer in front, by that layer's cover.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 layer = SAMPLE(Sampler_sAlphaMeshLinearDepth, uv).xyw;
  float layerDepth = layer.y * 0.003921569 + layer.x;
  float solid = layer.z < 0.1 ? 0.0 : 1.0;
  float present = (layerDepth > 0.0 ? 1.0 : 0.0) * Post.sForceLinearDepthOffset;
  float cover = clamp(layer.z * solid + present, 0.0, 1.0);
  float scene = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  float depth = scene >= layerDepth ? cover * (layerDepth - scene) + scene : scene;
  float z = -(depth * Post.sZRange + Post.sZNearClip);
  float far = Post.sDofFarSharpPlaneZ < z ? 0.0 : (max(z, Post.sDofFarBlurryPlaneZ) - Post.sDofFarSharpPlaneZ) * Post.sDofFarScale;
  float near = (min(z, Post.sDofNearBlurryPlaneZ) - Post.sDofNearSharpPlaneZ) * Post.sDofNearScale;
  float confusion = Post.sDofNearSharpPlaneZ < z ? near : far;
  OUT(o0, vec4(SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor, confusion * 0.5 + 0.5));
}
