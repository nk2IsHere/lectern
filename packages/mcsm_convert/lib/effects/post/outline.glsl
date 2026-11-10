// The brush outline's sources: depth packed in two channels with the
// normal's facing (CreateOutlineSrc), its quarter-size reduction (nearest
// depth, most facing), and the outline (CreateOutline): a Sobel filter over
// the packed source, its edge strength from the depth and facing gradients,
// dimmed on bright pixels, with the depth gradient's direction.
// Depth in [0, 1] split into a coarse and a fine 8-bit part.
vec2 packDepth(float d) {
  vec2 p = fract(d * vec2(1.0, 255.0));
  return vec2(fma(-p.y, 0.003921569, p.x), p.y);
}

float unpackDepth(vec2 p) { return fma(p.y, 0.003921569, p.x); }

#if defined(OUTLINE_SOURCE)
void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 n = fma(SAMPLE(Sampler_sGBuffer0Map, uv).xy, vec2(4.0), vec2(-2.0));
  float facing = fma(-fma(n.y, n.y, n.x * n.x), 0.5, 1.0);
  OUT(o0, vec4(packDepth(SAMPLE(Sampler_sLinearDepthMap, uv).x), fma(facing, 0.5, 0.5), 0.0));
}
#elif defined(OUTLINE_QUARTER)
void shaderMain() {
  vec3 a = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD2.xy).xyz, b = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD2.zw).xyz;
  float depth = min(unpackDepth(b.xy), unpackDepth(a.xy));
  float facing = max(a.z, b.z);
  vec3 c = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.zw).xyz;
  facing = max(facing, c.z);
  depth = min(depth, unpackDepth(c.xy));
  vec3 d = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy).xyz;
  facing = max(facing, d.z);
  depth = min(depth, unpackDepth(d.xy));
  OUT(o0, vec4(packDepth(depth), facing, 0.0));
}
#else
vec3 tap(vec2 at) { return SAMPLE_LOD(Sampler_sPostInput1, at).xyz; }

void shaderMain() {
  vec2 uv = IN_TEXCOORD0.xy;
  float depth = unpackDepth(SAMPLE(Sampler_sPostInput1, uv).xy);
  // The filter's reach: the camera's filter size over depth, capped at two
  // game pixels, scaled by the outline's size, at least half a pixel.
  vec2 o = min(Camera.sInvGameSize + Camera.sInvGameSize, Camera.sCameraFilterSize / vec2(depth)) * Brush.sBrushOutlineSize;
  o = max(Camera.sBackbufferParams.xy * 0.5, o);
  vec3 a = tap(uv - o), b = tap(uv + vec2(0.0, -o.y)), c = tap(uv + vec2(-o.x, 0.0));
  vec3 gx = fma(-c, vec3(2.0), -a);
  vec3 gy = fma(b, vec3(2.0), a);
  vec3 d = tap(uv + vec2(o.x, -o.y)), e = tap(uv + o);
  gy = gy + d;
  vec3 f = tap(fma(o, vec2(-1.0, 1.0), uv));
  gy = gy - f;
  gx = d + (gx - f);
  vec3 g = tap(uv + vec2(0.0, o.y)), h = tap(uv + vec2(o.x, 0.0));
  gx = e + fma(h, vec3(2.0), gx);
  gy = -e + fma(-g, vec3(2.0), gy);
  vec3 m = fma(gx, gx, gy * gy);
  vec2 dir = vec2(unpackDepth(gx.xy), -unpackDepth(gy.xy));
  float facing = clamp(exp2(log2(m.z) * 0.4) - 0.1, 0.0, 1.0);
  float edge = sqrt(clamp(exp2(log2(unpackDepth(m.xy)) * Brush.sBrushOutlineFalloff) - Brush.sBrushOutlineThreshold, 0.0, 1.0));
  vec3 colour = SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor;
  float bright = fma(colour.z, 0.33, fma(colour.y, 0.33, colour.x * 0.33));
  edge = edge * (1.0 - clamp((bright - Brush.sBrushOutlineColorThreshold) * 4.0, 0.0, 1.0));
  facing = facing * SAMPLE(Sampler_sGBuffer1Map, uv).z;
  dir = inversesqrt(fma(dir.y, dir.y, dir.x * dir.x)) * dir;
  OUT(o0, vec4(fma(dir, vec2(0.5), vec2(0.5)), facing * edge, facing));
}
#endif
