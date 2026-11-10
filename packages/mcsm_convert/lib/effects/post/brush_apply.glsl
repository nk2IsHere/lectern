// The brush look's later passes, one per define: the colour read at each
// pixel's offset (BRUSH_APPLY); the colour where no outline is
// (BRUSH_BLUR_PREPARE); and the outline's blur along it (BRUSH_BLUR): eight
// taps of a fixed scatter, squashed across the outline's direction, each
// weighted by both pixels' outline strength.
#if defined(BRUSH_APPLY)
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, SAMPLE(Sampler_sPostInput1, uv).xy + uv));
}
#elif defined(BRUSH_BLUR_PREPARE)
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  if (0.0 < SAMPLE_LOD(Sampler_sPostInput1, uv).z) discard;
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, uv));
}
#else
const vec2 SCATTER[8] = vec2[8](vec2(0.682272017, -0.671239018), vec2(0.0122640003, -0.0383430012),
  vec2(0.715996981, 0.277637988), vec2(0.0501339994, -0.682555974), vec2(0.276623994, 0.689957976),
  vec2(-0.355529994, 0.756470978), vec2(-0.746353984, 0.118522003), vec2(-0.577947974, -0.736581028));

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float depth = SAMPLE(Sampler_sLinearDepthMap, uv).x;
  vec3 outline = SAMPLE(Sampler_sPostInput1, uv).xyz;
  vec2 dir = fma(outline.xy, vec2(2.0), vec2(-1.0));
  vec2 across = vec2(dir.y, -dir.x);
  vec2 back = Camera.sBackbufferParams.xy;
  vec2 reach = max(min(Camera.sCameraFilterSize / vec2(depth), back + back) * 3.0, back * 0.5);
  float e = Camera.sBufferToExposedColor;
  vec3 sum = SAMPLE(Sampler_sPostInput0, uv).rgb * e;
  float total = 1.0;
  for (int i = 0; i < 8; i++) {
    vec2 o = SCATTER[i];
    float t = fma(across.y, o.y, across.x * o.x);
    vec2 p = fma(fma(-across, vec2(t), o), vec2(0.5), vec2(t) * across);
    vec2 at = fma(p, reach, uv);
    float w = clamp(outline.z * SAMPLE(Sampler_sPostInput1, at).z * 16.0, 0.0, 1.0);
    sum = fma(SAMPLE(Sampler_sPostInput0, at).rgb * e, vec3(w), sum);
    total += w;
  }
  OUT(o0, vec4(sum / vec3(total) * Camera.sExposedColorToBuffer, 1.0));
}
#endif
