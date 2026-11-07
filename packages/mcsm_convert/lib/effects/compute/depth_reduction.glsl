// The scene's depth range, in passes: each 16 × 16 group reduces to one texel of
// (nearest, nearest marked, farthest, farthest marked), and the last pass to the
// one value the cascades fit to.
void put(uint slot, vec4 v) {
  uvec4 bits = floatBitsToUint(v);
  g0[slot * 4u] = bits.x;
  g0[slot * 4u + 1u] = bits.y;
  g0[slot * 4u + 2u] = bits.z;
  g0[slot * 4u + 3u] = bits.w;
}

vec4 get(uint slot) {
  return uintBitsToFloat(uvec4(g0[slot * 4u], g0[slot * 4u + 1u], g0[slot * 4u + 2u], g0[slot * 4u + 3u]));
}

vec4 source(ivec2 at) {
#ifdef DEPTH_FIRST
  uint stencil = texelFetch(Sampler_sPostInput1, at, 0).y;
  if ((stencil & 3u) == 0u) return vec4(1.0, 1.0, 0.0, 0.0);
  float near = Camera.sCameraNear, far = Camera.sCameraFar;
  float raw = texelFetch(Sampler_sPostOutput0, at, 0).x;
  float depth = clamp((raw * far - near) / (far - near), 0.0, 1.0);
  bool marked = (stencil & 2u) != 0u;
  return vec4(depth, marked ? depth : 1.0, depth, marked ? depth : 0.0);
#else
#ifdef DEPTH_LAST
  vec4 v = texelFetch(sBufferDepthRange, at, 0);
#else
  vec4 v = texelFetch(Sampler_sPostOutput0, at, 0);
#endif
  // A cleared texel holds zero, which isn't a nearest depth.
  v.xy = mix(v.xy, vec2(1.0), equal(v.xy, vec2(0.0)));
  return v;
#endif
}

void shaderMain() {
  ivec2 at = ivec2(gl_WorkGroupID.xy) * 16 + ivec2(gl_LocalInvocationID.xy);
  at = min(Camera.sViewportInt.xy - 1, at);
  uint me = gl_LocalInvocationIndex;
  put(me, source(at));
  memoryBarrierShared();
  barrier();
  for (uint stride = 128u; stride > 0u; stride >>= 1u) {
    if (me < stride) {
      vec4 a = get(me), b = get(me + stride);
      put(me, vec4(min(a.xy, b.xy), max(a.zw, b.zw)));
    }
    memoryBarrierShared();
    barrier();
  }
  if (me == 0u) {
#ifdef DEPTH_LAST
    imageStore(u0, 0, get(0u));
#else
    imageStore(u0, ivec2(gl_WorkGroupID.xy), get(0u));
#endif
  }
}
