// Scene colour with its circle of confusion in alpha, from the nearer of the
// opaque depth and the transparent layer in front, by that layer's cover.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 layer = SAMPLE(Sampler_sAlphaMeshLinearDepth, uv).xyw;
  float layerDepth = layer.y * 0.003921569 + layer.x;
  float solid = layer.z < 0.1 ? 0.0 : 1.0;
  float present = (layerDepth > 0.0 ? 1.0 : 0.0) * POST(44).w;
  float cover = clamp(layer.z * solid + present, 0.0, 1.0);
  float scene = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  float depth = scene >= layerDepth ? cover * (layerDepth - scene) + scene : scene;
  float z = -(depth * POST(13).z + POST(41).y);
  float far = POST(15).x < z ? 0.0 : (max(z, POST(15).y) - POST(15).x) * POST(15).w;
  float near = (min(z, POST(14).z) - POST(14).w) * POST(15).z;
  float confusion = POST(14).w < z ? near : far;
  OUT(o0, vec4(SAMPLE(Sampler_sPostInput0, uv).rgb * CAMERA(6).z, confusion * 0.5 + 0.5));
}
