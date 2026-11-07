// One thread per triangle with adjacency (six indices, tips between the corners):
// finds the feature lines the triangle owns and writes each as six vertices of
// a screen-wide quad. Edge lines test the triangle's three edges; smooth lines
// run where the interpolated normal turns away from the eye. Totals go through
// a shared counter, then one atomic per group into the indirect draw's count.
#if defined(VAR_CREASE_LINES) || defined(VAR_BOUNDARY_LINES) || defined(VAR_JAGGED_LINES)
#define EDGE_LINES
#endif
#if defined(VAR_SMOOTH_LINES) && !defined(EDGE_LINES)
#define SMOOTH_LINES
#endif

#if defined(EDGE_LINES) && defined(VAR_SMOOTH_LINES)
// Creases and smooth lines together draw nothing.
void shaderMain() {
}
#elif !defined(EDGE_LINES) && !defined(SMOOTH_LINES)
// No line types: nothing to add to the count.
void shaderMain() {
  if (gl_LocalInvocationID.x == 0u) {
    imageAtomicAdd(u0, int(MeshDynamicBatch.sMeshLineGenerationBatchIndex) * 5, 0u);
  }
}
#else
vec3 points[6];
vec3 eye;

vec3 rotated(vec3 v) {
  vec4 o0 = Object.sWorldMatrix[0], o1 = Object.sWorldMatrix[1], o2 = Object.sWorldMatrix[2];
  return vec3(
    fma(v.z, o0.z, fma(v.y, o0.y, v.x * o0.x)),
    fma(v.z, o1.z, fma(v.y, o1.y, v.x * o1.x)),
    fma(v.z, o2.z, fma(v.y, o2.y, v.x * o2.x)));
}

vec3 unit(vec3 v) {
  return v * inversesqrt(fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)));
}

vec3 pointAt(uint index) {
  uint at = index * Mesh.sMeshSrcVertexStride >> 2u;
  vec3 p = uintBitsToFloat(uvec3(t0_buf.d[at], t0_buf.d[at + 1u], t0_buf.d[at + 2u]));
  return vec3(Object.sWorldMatrix[0].w, Object.sWorldMatrix[1].w, Object.sWorldMatrix[2].w) + rotated(p);
}

float separation(vec3 a, vec3 b) {
  vec3 v = a - b;
  return sqrt(fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)));
}

vec4 clipOf(vec3 p) {
  vec4 v = fma(p.zzzz, Camera.sViewProjectionMatrix[2], fma(p.xxxx, Camera.sViewProjectionMatrix[0], p.yyyy * Camera.sViewProjectionMatrix[1]));
  return v + Camera.sViewProjectionMatrix[3];
}

// Lines thin out with distance, down to nothing at the far end of the fade.
float fadeAt(vec3 p, float scale, float range) {
  vec3 v = p - eye;
  float d = sqrt(fma(v.z, v.z, fma(v.y, v.y, v.x * v.x)));
  return 1.0 - max(fma(-Scene.sNPRLineAlphaBias, scale, d), 0.000001) / range;
}

void writeVertex(uint slot, vec4 position, vec4 place) {
  uint stride = Mesh.sMeshDstVertexStride;
  uint at = slot * stride >> 2u;
  u0.d[at] = packHalf2x16(position.xy);
  u0.d[at + 1u] = packHalf2x16(position.zw);
  uvec4 bits = floatBitsToUint(place);
  uint rest = slot * stride + 8u >> 2u;
  u0.d[rest] = bits.x;
  u0.d[rest + 1u] = bits.y;
  u0.d[rest + 2u] = bits.z;
  u0.d[rest + 3u] = bits.w;
}

// Six vertices, the ends doubled so quads chain through degenerate triangles.
void writeQuad(uint slot, vec4 a, vec4 b, vec4 c, vec4 d, vec4 from, vec4 to) {
  writeVertex(slot, a, from);
  writeVertex(slot + 1u, a, from);
  writeVertex(slot + 2u, b, from);
  writeVertex(slot + 3u, c, to);
  writeVertex(slot + 4u, d, to);
  writeVertex(slot + 5u, d, to);
}

vec4 shifted(vec4 clip, vec2 by) {
  return clip + vec4(clip.w * by, 0.0, 0.0);
}

#ifdef EDGE_LINES
ivec2 edges[3];
#else
vec3 normals[6];
ivec2 pairs[6];
vec2 weights[6];

vec3 normalAt(uint index) {
  uint at = index * Mesh.sMeshSrcVertexStride + uint(Mesh.sMeshNormal0SrcOffset) >> 2u;
  int bits = int(t0_buf.d[at]);
  ivec3 b = ivec3(bitfieldExtract(bits, 0, 8), bitfieldExtract(bits, 8, 8), bitfieldExtract(bits, 16, 8));
  return unit(rotated(max(vec3(b) * 0.007874016, vec3(-1.0))));
}

float facing(int i) {
  vec3 v = unit(eye - points[i]);
  vec3 n = normals[i];
  return fma(v.z, n.z, fma(v.y, n.y, v.x * n.x));
}

// Whether the silhouette crosses the edge, and where as weights on its ends.
bool crossing(int a, int b, int slot) {
  float fa = facing(a), fb = facing(b);
  if ((fa < 0.0 && 0.0 < fb) || (fb < 0.0 && 0.0 < fa)) {
    pairs[slot] = ivec2(a, b);
    weights[slot] = vec2(fb / (fb - fa), fa / (fa - fb));
    return true;
  }
  return false;
}
#endif

#if defined(VAR_CREASE_LINES) || defined(VAR_JAGGED_LINES)
vec3 faceNormal(vec3 a, vec3 b, vec3 c) {
  return unit(cross(unit(b - a), unit(c - a)));
}

vec3 toEyeFrom(vec3 a, vec3 b, vec3 c) {
  return unit(fma(-(a + b + c), vec3(0.33333334), eye));
}
#endif

#ifdef VAR_CREASE_LINES
// Polynomial arc cosine, as the crease limits were tuned against.
float angleOf(float x) {
  float a = abs(x);
  float root = sqrt(1.0 - a);
  float poly = fma(fma(fma(a, -0.0187293, 0.074261), a, -0.2121144), a, 1.5707288);
  float flip = x < -x ? fma(root * poly, -2.0, 3.1415927) : 0.0;
  return fma(poly, root, flip);
}
#endif

void shaderMain() {
  if (gl_LocalInvocationID.x == 0u) {
    g1[0] = 0u;
  }
  uint triangles = MeshBatch.sMeshBatchNumPrimitives;
  uint first = min(triangles - 1u, gl_GlobalInvocationID.x) * 6u + MeshBatch.sMeshBatchAdjacencyStartIndex;
  memoryBarrierShared();
  barrier();

  eye = Camera.sCameraPosition;
  for (int i = 0; i < 6; i++) {
    uint index = texelFetch(sBufferIndices, int(first) + i).x;
    points[i] = pointAt(index);
#ifdef SMOOTH_LINES
    normals[i] = normalAt(index);
#endif
  }

  float spread = 0.866043 / Camera.sBackbufferParams.y;
  float scale = 1.0 / Camera.sTanCameraVFOV / Camera.sBackbufferParams.y / spread;
  float range = max(fma(Scene.sNPRLineAlphaFalloff, scale, -(scale * Scene.sNPRLineAlphaBias)), 0.01);

  uint lines = 0u;
#ifdef VAR_JAGGED_LINES
  bool facesEye = dot(faceNormal(points[0], points[2], points[4]), toEyeFrom(points[0], points[2], points[4])) >= 0.0;
#endif
  for (int i = 0; i < 6; i += 2) {
    int next = (i + 2) % 6, last = (i + 4) % 6;
    if (0.000001 >= separation(points[i], points[i + 1])) {
      continue;
    }
#ifdef SMOOTH_LINES
    int found = crossing(i, next, int(lines) * 2) ? 1 : 0;
    if (crossing(next, last, int(lines) * 2 + found)) {
      found++;
    }
    if (found == 2) {
      lines++;
    }
#else
    bool keep = false;
#ifdef VAR_BOUNDARY_LINES
    keep = separation(points[i + 1], points[last]) < 0.000001;
#endif
#if defined(VAR_CREASE_LINES) || defined(VAR_JAGGED_LINES)
    if (!keep) {
      vec3 beyond = faceNormal(points[i], points[i + 1], points[next]);
#ifdef VAR_CREASE_LINES
      vec3 own = faceNormal(points[0], points[2], points[4]);
      float angle = angleOf(clamp(dot(own, beyond), -1.0, 1.0));
      keep = angle >= 0.87266386 && angle < 3.1241367;
#endif
#ifdef VAR_JAGGED_LINES
      keep = keep || (facesEye && 0.0 >= dot(beyond, toEyeFrom(points[i + 1], points[i], points[next])));
#endif
    }
#endif
    if (keep) {
      edges[lines] = ivec2(i, next);
      lines++;
    }
#endif
  }

  if (gl_GlobalInvocationID.x >= triangles) {
    lines = 0u;
  }
  uint mine = atomicAdd(g1[0], lines * 6u);
  memoryBarrierShared();
  barrier();
  if (gl_LocalInvocationID.x == 0u) {
    g0[0] = imageAtomicAdd(u1, int(MeshDynamicBatch.sMeshLineGenerationBatchIndex) * 5, g1[0]);
  }
  memoryBarrierShared();
  memoryBarrier();
  barrier();
  uint slot = g0[0] + mine;

  vec2 pixel = Camera.sBackbufferParams.xy, width = Camera.sRelativePresentationScale;
  for (uint line = 0u; line < lines; line++) {
#ifdef EDGE_LINES
    vec3 p0 = points[edges[line].x], p1 = points[edges[line].y];
    vec4 c0 = clipOf(p0), c1 = clipOf(p1);
    vec3 n0 = c0.xyz / c0.w, n1 = c1.xyz / c1.w;
    vec3 s0 = vec3((n0.xy + 1.0) * 0.5 / pixel, fma(n0.z, 0.5, 0.5));
    vec3 s1 = vec3((n1.xy + 1.0) * 0.5 / pixel, fma(n1.z, 0.5, 0.5));
    vec2 along = unit(s1 - s0).xy;
    vec2 left = vec2(-along.y, along.x) * width * pixel;
    vec2 right = vec2(along.y, -along.x) * width * pixel;
    left += left;
    right += right;
    vec4 a = shifted(c0, left), b = shifted(c0, right);
    vec4 c = shifted(c1, left), d = shifted(c1, right);
#else
    int k = int(line) * 2;
    vec2 w0 = weights[k], w1 = weights[k + 1];
    ivec2 e0 = pairs[k], e1 = pairs[k + 1];
    vec3 p0 = fma(w0.xxx, points[e0.x], w0.y * points[e0.y]);
    vec3 p1 = fma(w1.xxx, points[e1.x], w1.y * points[e1.y]);
    vec3 m0 = fma(w0.xxx, normals[e0.x], w0.y * normals[e0.y]);
    vec3 m1 = fma(w1.xxx, normals[e1.x], w1.y * normals[e1.y]);
    vec4 c0 = clipOf(p0), c1 = clipOf(p1);
    // Offsets follow the projected normal; its base stays in clip space.
    vec4 q0 = clipOf(p0 + m0), q1 = clipOf(p1 + m1);
    vec2 d0 = q0.xy / q0.w - c0.xy, d1 = q1.xy / q1.w - c1.xy;
    d0 *= inversesqrt(fma(d0.y, d0.y, d0.x * d0.x));
    d1 *= inversesqrt(fma(d1.y, d1.y, d1.x * d1.x));
    vec2 o0 = max(w0.x + w0.y, 1.0) * d0 * width * pixel * 2.0;
    vec2 o1 = max(w1.x + w1.y, 1.0) * d1 * width * pixel * 2.0;
    vec4 a = shifted(c0, o0), b = shifted(c0, -o0);
    vec4 c = shifted(c1, o1), d = shifted(c1, -o1);
#endif
    writeQuad(slot + line * 6u, a, b, c, d, vec4(p0, fadeAt(p0, scale, range)), vec4(p1, fadeAt(p1, scale, range)));
  }
}
#endif
