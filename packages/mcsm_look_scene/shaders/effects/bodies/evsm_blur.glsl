// A moment blur along one row (rows: the group's y) or column (columns: its
// x) a group, as the fit's dispatch sizes have it, in 256 lanes of up to
// four texels each. Each texel's arithmetic is the exe's. A form sets
// RADIUS, the taps on each side, and RESOLUTION, a map 1,024, 504 or 244
// texels wide. LOAD(me, id) gives the moments of texel me of the line at id.
#if RESOLUTION == 2
#define LAST 243
#elif RESOLUTION == 1
#define LAST 503
#else
#define LAST 1023
#endif

shared uint g0[4096];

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
#if SDSM
  return texelFetch(sBufferShadowCascades, int(Simple.sIndex) * 13 + 7).x;
#else
  return Shadow.sShadowFilterRadius;
#endif
}

const int LANES = 256;

void blurLine(int line) {
  int lane = int(gl_LocalInvocationID.x);
  for (int me = lane; me <= LAST; me += LANES) {
    ivec2 id = texelOf(line, me);
    put(uint(me), LOAD(id));
  }
  memoryBarrierShared();
  barrier();

  float width = blurWidth();
  float scale = 1.0 / (width + width);
  for (int me = lane; me <= LAST; me += LANES) {
    vec4 sum = get(min(me, LAST)) * (clamp(width + 0.5, 0.0, 1.0) * scale);
    for (int k = 1; k <= RADIUS; k++) {
      float w = clamp(width + 0.5 - float(k), 0.0, 1.0) * scale;
      sum += (get(max(me - k, 0)) + get(min(me + k, LAST))) * w;
    }
    store(texelOf(line, me), sum);
  }
}
