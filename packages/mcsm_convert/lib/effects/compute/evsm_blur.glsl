// Moment shadow maps, blurred: the horizontal pass turns two MSAA depth samples
// into four moments, and both passes blur a row or column held in shared memory,
// with fractional width by per-tap weights.
// local_size: 256 1 1
// Features: SHADOW_INPUT_2x POST_SHADOW_SDSM SHADOW_RESOLUTION_LOW SHADOW_RESOLUTION_MED POST_TEXTURE_ARRAY
#ifdef SHADOW_RESOLUTION_LOW
#define LAST 243
#elif defined(SHADOW_RESOLUTION_MED)
#define LAST 503
#else
#define LAST 1023
#endif

// Hamburger moments in the quantised basis the shadow lookups undo.
vec4 moments(float z) {
  float z2 = z * z, z3 = z * z2, z4 = z2 * z2;
  return vec4(
    fma(z4, 39.370327, fma(z3, -68.571075, fma(z2, 32.237038, z * -2.072247))) + 0.035956,
    fma(z4, -35.364902, fma(z3, 82.03597, fma(z2, -59.4684, z * 13.794886))),
    fma(z4, -6.654349, fma(z3, 9.349655, fma(z2, -1.907747, z * 0.105878))),
    fma(z4, -23.972805, fma(z3, 47.94561, fma(z2, -33.76521, z * 9.792406))));
}

#ifdef EVSM_HORIZONTAL
float depthSample(ivec2 at, int s) {
#if defined(POST_SHADOW_SDSM) && defined(SHADOW_INPUT_2x)
  return min(texelFetch(Sampler_sPostInput1, at, s).x, texelFetch(Sampler_sPostInput0, at, s).x);
#elif defined(POST_SHADOW_SDSM)
  return texelFetch(Sampler_sPostInput0, at, s).x;
#elif defined(SHADOW_INPUT_2x)
  return min(texelFetch(Sampler_sPostInput1, at, s).x, texelFetch(Sampler_sPostOutput0, at, s).x);
#else
  return texelFetch(Sampler_sPostOutput0, at, s).x;
#endif
}
#endif

void store(ivec2 id, vec4 v) {
  ivec2 to = id + Camera.sViewportInt.zw;
#ifdef POST_TEXTURE_ARRAY
  imageStore(u0, ivec3(to, 0), v);
#else
  imageStore(u0, to, v);
#endif
}

#if EVSM_RADIUS == 0
// Blur0: the moments as they are.
void shaderMain() {
  ivec2 id = ivec2(gl_GlobalInvocationID.xy);
  // The last group along x overhangs a 504 or 244 map (Blur0's variants
  // carry no resolution feature, so the map's own width bounds it).
#ifdef POST_SHADOW_SDSM
  if (id.x >= textureSize(Sampler_sPostInput0).x) return;
#else
  if (id.x >= textureSize(Sampler_sPostOutput0).x) return;
#endif
  ivec2 at = id + ivec2(Simple.sCopyOffset);
  vec4 a = moments(depthSample(at, 1)) * 0.5;
  store(id, fma(moments(depthSample(at, 0)), vec4(0.5), a));
}
#else
void put(uint slot, vec4 v) {
  uvec4 bits = floatBitsToUint(v);
  g0[slot * 4u] = bits.x;
  g0[slot * 4u + 1u] = bits.y;
  g0[slot * 4u + 2u] = bits.z;
  g0[slot * 4u + 3u] = bits.w;
}

vec4 get(int slot) {
  uint s = uint(slot) * 4u;
  return uintBitsToFloat(uvec4(g0[s], g0[s + 1u], g0[s + 2u], g0[s + 3u]));
}
float blurWidth() {
#ifdef POST_SHADOW_SDSM
  return texelFetch(sBufferShadowCascades, int(Simple.sIndex) * 13 + 7).x;
#else
  return Shadow.sShadowFilterRadius;
#endif
}

// One row (horizontal: the group's y) or column (vertical: its x) a group,
// as the fit's dispatch sizes have it, in 256 lanes of up to four texels
// each (the exe's one thread a texel kept 1,024 threads waiting on one
// barrier); each texel's arithmetic is the exe's.
const int LANES = 256;

ivec2 texelOf(int line, int me) {
#ifdef EVSM_HORIZONTAL
  return ivec2(me, line);
#else
  return ivec2(line, me);
#endif
}

void shaderMain() {
#ifdef EVSM_HORIZONTAL
  int line = int(gl_WorkGroupID.y);
#else
  int line = int(gl_WorkGroupID.x);
#endif
  int lane = int(gl_LocalInvocationID.x);
  for (int me = lane; me <= LAST; me += LANES) {
    ivec2 id = texelOf(line, me);
#ifdef EVSM_HORIZONTAL
    ivec2 at = id + ivec2(Simple.sCopyOffset);
    vec4 a = moments(depthSample(at, 1)) * 0.5;
    put(uint(me), fma(moments(depthSample(at, 0)), vec4(0.5), a));
#elif defined(POST_SHADOW_SDSM)
    put(uint(me), texelFetch(Sampler_sPostInput0, id, 0));
#else
    put(uint(me), texelFetch(Sampler_sPostOutput0, id, 0));
#endif
  }
  memoryBarrierShared();
  barrier();

  float width = blurWidth();
  float scale = 1.0 / (width + width);
  for (int me = lane; me <= LAST; me += LANES) {
    vec4 sum = get(min(me, LAST)) * (clamp(width + 0.5, 0.0, 1.0) * scale);
    for (int k = 1; k <= EVSM_RADIUS; k++) {
      float w = clamp(width + 0.5 - float(k), 0.0, 1.0) * scale;
      sum += (get(max(me - k, 0)) + get(min(me + k, LAST))) * w;
    }
    store(texelOf(line, me), sum);
  }
}
#endif
