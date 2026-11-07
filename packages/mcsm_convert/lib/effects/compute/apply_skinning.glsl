// One thread per vertex: blends four bone matrices, moves the result into the
// object's space, then writes the position and whichever packed normal, tangent
// and binormal the mesh carries. Sources and targets are raw vertex buffers with
// their strides in the mesh rows.
vec4 blend(uvec4 bones, int row, vec4 weights) {
  vec4 sum = texelFetch(sSkinningBuffer, int(bones.y) * 3 + row) * weights.y;
  sum = fma(texelFetch(sSkinningBuffer, int(bones.x) * 3 + row), weights.xxxx, sum);
  sum = fma(texelFetch(sSkinningBuffer, int(bones.z) * 3 + row), weights.zzzz, sum);
  return fma(texelFetch(sSkinningBuffer, int(bones.w) * 3 + row), weights.wwww, sum);
}

vec4 inObject(vec4 m0, vec4 m1, vec4 m2, vec4 o) {
  return fma(m2, o.zzzz, fma(m0, o.xxxx, m1 * o.y));
}

vec3 rotate(vec3 v, vec4 r0, vec4 r1, vec4 r2) {
  return vec3(
    fma(v.z, r0.z, fma(v.y, r0.y, v.x * r0.x)),
    fma(v.z, r1.z, fma(v.y, r1.y, v.x * r1.x)),
    fma(v.z, r2.z, fma(v.y, r2.y, v.x * r2.x)));
}

// Signed bytes, 127 to one; the fourth byte carries through unrotated.
uint repacked(uint bits, vec4 r0, vec4 r1, vec4 r2) {
  ivec4 b = ivec4(
    bitfieldExtract(int(bits), 0, 8),
    bitfieldExtract(int(bits), 8, 8),
    bitfieldExtract(int(bits), 16, 8),
    int(bits) >> 24);
  vec4 v = max(vec4(b) * 0.007874016, vec4(-1.0));
  vec3 n = rotate(v.xyz, r0, r1, r2);
  n *= inversesqrt(fma(n.z, n.z, fma(n.y, n.y, n.x * n.x)));
  vec4 out4 = clamp(vec4(n, v.w), vec4(-1.0), vec4(1.0));
  ivec4 q = ivec4(fma(out4, vec4(127.0), mix(vec4(-0.5), vec4(0.5), greaterThanEqual(out4, vec4(0.0)))));
  return uint(q.x & 255) | uint(q.y & 255) << 8 | uint(q.z & 255) << 16 | uint(q.w & 255) << 24;
}

void shaderMain() {
  uint id = gl_GlobalInvocationID.x;
  if (id >= Mesh.sMeshVertexCount) {
    return;
  }
  uint from = id * Mesh.sMeshSrcVertexStride >> 2u;
  uint to = id * Mesh.sMeshDstVertexStride >> 2u;

  vec3 position = uintBitsToFloat(uvec3(t1_buf.d[from], t1_buf.d[from + 1u], t1_buf.d[from + 2u]));
  uvec3 skin = uvec3(t1_buf.d[from + 3u], t1_buf.d[from + 4u], t1_buf.d[from + 5u]);
  vec4 weights = vec4(skin.x & 0xffffu, skin.x >> 16u, skin.y & 0xffffu, skin.y >> 16u) * 0.000015259022;
  uvec4 bones = uvec4(skin.z & 255u, skin.z >> 8u & 255u, skin.z >> 16u & 255u, skin.z >> 24u);

  vec4 m0 = blend(bones, 0, weights);
  vec4 m1 = blend(bones, 1, weights);
  vec4 m2 = blend(bones, 2, weights);
  vec4 o0 = Object.sWorldMatrix[0], o1 = Object.sWorldMatrix[1], o2 = Object.sWorldMatrix[2];
  vec4 r0 = inObject(m0, m1, m2, o0);
  vec4 r1 = inObject(m0, m1, m2, o1);
  vec4 r2 = inObject(m0, m1, m2, o2);

  vec3 moved = vec3(r0.w + o0.w, r1.w + o1.w, r2.w + o2.w) + rotate(position, r0, r1, r2);
  uvec3 bits = floatBitsToUint(moved);
  u0.d[to] = bits.x;
  u0.d[to + 1u] = bits.y;
  u0.d[to + 2u] = bits.z;

  // The mesh row counts how many of normal, tangent and binormal it has.
  for (uint i = 0u; i < 3u && i < Mesh.sMeshNormalCount; i++) {
    u0.d[to + 3u + i] = repacked(t1_buf.d[from + 6u + i], r0, r1, r2);
  }
}
