// Small kernels, one per define.
#if defined(SMALL_CLEAR_INDIRECT_DRAW)
// One indirect draw's five arguments reset: no vertices, one instance.
void shaderMain() {
  int at = int(gl_GlobalInvocationID.x) * 5;
  imageStore(u0, at, uvec4(0u));
  imageStore(u0, at + 1, uvec4(1u));
  imageStore(u0, at + 2, uvec4(0u));
  imageStore(u0, at + 3, uvec4(0u));
  imageStore(u0, at + 4, uvec4(0u));
}
#elif defined(SMALL_COMPUTE_TEST)
// A test kernel: each texel's mean of its three channels, in all four.
void shaderMain() {
  ivec2 at = ivec2(gl_GlobalInvocationID.xy);
  vec3 c = texelFetch(Sampler_sPostOutput0, at, 0).xyz;
  imageStore(u0, at, vec4(fma(c.z, 0.33333334, fma(c.y, 0.33333334, c.x * 0.33333334))));
}
#endif
