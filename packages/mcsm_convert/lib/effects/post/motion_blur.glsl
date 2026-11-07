// Sixteen steps along the pixel's velocity, taking only what moves itself.
vec2 velocity(vec2 stored) {
  return stored * 2.0 - 1.0;
}

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 v = velocity(SAMPLE(Sampler_sPostInput1, uv).zw);
  vec2 along = vec2(v.x, -v.y) * POST(40).x;
  vec3 sum = SAMPLE(Sampler_sPostInput0, uv).rgb * CAMERA(6).z;
  float count = 1.0;
  for (float i = 0.0; i < 16.0; i += 1.0) {
    vec2 at = along * i * 0.0625 + uv;
    vec2 there = velocity(SAMPLE_LOD(Sampler_sPostInput1, at).zw);
    if (dot(there, there) > 0.0025000002) {
      sum += SAMPLE_LOD(Sampler_sPostInput0, at).rgb * CAMERA(6).z;
      count += 1.0;
    }
  }
  OUT(o0, vec4(sum / count * CAMERA(6).y, 1.0));
}
