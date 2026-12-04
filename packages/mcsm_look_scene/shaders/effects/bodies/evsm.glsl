// The moments of a shadow map's depth and the store of a moment map, shared
// by the moment blurs. A form sets SDSM for a cascade map, INPUT_2X for a
// map of two depth targets and ARRAY for a store into a texture array.

// Hamburger moments in the quantised basis the shadow lookups undo.
vec4 moments(float z) {
  float z2 = z * z, z3 = z * z2, z4 = z2 * z2;
  return vec4(
    fma(z4, 39.370327, fma(z3, -68.571075, fma(z2, 32.237038, z * -2.072247))) + 0.035956,
    fma(z4, -35.364902, fma(z3, 82.03597, fma(z2, -59.4684, z * 13.794886))),
    fma(z4, -6.654349, fma(z3, 9.349655, fma(z2, -1.907747, z * 0.105878))),
    fma(z4, -23.972805, fma(z3, 47.94561, fma(z2, -33.76521, z * 9.792406))));
}

#ifdef READS_DEPTH
float depthSample(ivec2 at, int s) {
#if SDSM && INPUT_2X
  return min(texelFetch(Sampler_sPostInput1, at, s).x, texelFetch(Sampler_sPostInput0, at, s).x);
#elif SDSM
  return texelFetch(Sampler_sPostInput0, at, s).x;
#elif INPUT_2X
  return min(texelFetch(Sampler_sPostInput1, at, s).x, texelFetch(Sampler_sPostOutput0, at, s).x);
#else
  return texelFetch(Sampler_sPostOutput0, at, s).x;
#endif
}

// The mean moments of a texel's two depth samples.
vec4 texelMoments(ivec2 at) {
  vec4 a = moments(depthSample(at, 1)) * 0.5;
  return fma(moments(depthSample(at, 0)), vec4(0.5), a);
}
#endif

void store(ivec2 id, vec4 v) {
  ivec2 to = id + Camera.sViewportInt.zw;
#if ARRAY
  imageStore(u0, ivec3(to, 0), v);
#else
  imageStore(u0, to, v);
#endif
}
