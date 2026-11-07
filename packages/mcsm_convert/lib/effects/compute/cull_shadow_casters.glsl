// One thread per mesh batch: the bounding sphere against each cascade's six
// planes gives the first and last cascade it touches, written out as indexed
// indirect draw arguments and the cascade to start from.
const int CASCADES = 4;

float planeDistance(int row, vec3 at) {
  vec4 plane = texelFetch(sBufferIndirectArgs, row);
  return plane.w + fma(plane.z, at.z, fma(plane.y, at.y, plane.x * at.x));
}

float objectRow(int row, vec3 at) {
  vec4 m = uintBitsToFloat(BufferObject_B.data[row]);
  return fma(at.z, m.z, fma(at.y, m.y, at.x * m.x)) + m.w;
}

void shaderMain() {
  int id = int(gl_GlobalInvocationID.x);
  uvec4 first = texelFetch(sBufferMeshBounds, id * 2);
  uvec3 range = texelFetch(sBufferMeshBounds, id * 2 + 1).xyz;
  vec3 centre = uintBitsToFloat(first.xyz);
  float radius = uintBitsToFloat(first.w);
  vec3 at = vec3(objectRow(0, centre), objectRow(1, centre), objectRow(2, centre));

  uint lo = uint(CASCADES), hi = 0u;
  for (int c = 0; c < CASCADES; c++) {
    bool inside = true;
    for (int p = 8; p <= 13 && inside; p++) {
      inside = planeDistance(c * 13 + p, at) >= -radius;
    }
    if (inside) {
      lo = min(uint(c), lo);
      hi = max(uint(c), hi);
    }
  }

  uint count = hi >= lo ? hi + 1u - lo : 0u;
  uint indices = count > 0u ? range.y * 3u : 0u;
  imageStore(u0, id * 5, uvec4(indices));
  imageStore(u0, id * 5 + 1, uvec4(count));
  imageStore(u0, id * 5 + 2, uvec4(range.x));
  imageStore(u0, id * 5 + 3, uvec4(range.z));
  imageStore(u0, id * 5 + 4, uvec4(0u));
  imageStore(u1, id, uvec4(lo));
}
