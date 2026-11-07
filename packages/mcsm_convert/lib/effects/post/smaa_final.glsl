// SMAA's neighbourhood blending: move the sample toward the stronger edge.
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float left = SAMPLE(Sampler_sPostInput1, uv).x, top = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD2.zw).y;
  float right = SAMPLE(Sampler_sPostInput1, uv).z, bottom = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD2.xy).w;
  if (left + top + right + bottom < 0.00001) {
    OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, uv));
    return;
  }
  float horizontal = right < bottom ? bottom : -right;
  float vertical = left < top ? top : -left;
  vec2 offset = abs(vertical) < abs(horizontal) ? vec2(horizontal, 0.0) : vec2(0.0, vertical);
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, offset * Camera.sBackbufferParams.xy + uv));
}
