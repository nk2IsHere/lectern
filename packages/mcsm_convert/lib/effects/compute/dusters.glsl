// Enlighten's dusters lit by a point or spot light: each duster (a sample
// point of the scene's light transport) is tested against the light's
// moment shadow map, through the tetrahedral face that faces it for a
// point light, inside the cone for a spot; a group of 32 writes a mask of
// the ones the light reaches (above 1%). As in the shipped kernel, the mask
// word is cleared with no barrier before the adds.
float momentShadow(vec4 stored, float z, float toHalf, float bleed) {
  vec4 m = stored + vec4(-0.035956, 0.0, 0.0, 0.0);
  vec4 q = vec4(
    fma(m.w, 0.031942, fma(m.z, 0.792699, fma(m.y, 0.077197, m.x * 0.222774))),
    fma(m.w, -0.172282, fma(m.z, 0.796342, fma(m.y, 0.139463, m.x * 0.154968))),
    fma(m.w, -0.275801, fma(m.z, 0.725869, fma(m.y, 0.21202, m.x * 0.145199))),
    fma(m.w, -0.337613, fma(m.z, 0.653909, fma(m.y, 0.259143, m.x * 0.163127))));
  bool valid = q.x >= 0.000001;
  vec4 b = fma(vec4(toHalf), vec4(0.5) - q, q);
  float c0 = b.z - b.x * b.y;
  float c1 = b.y - b.x * b.x;
  float c2 = b.w - b.y * b.y;
  float det = fma(c2, c1, -c0 * c0);
  float inv1 = 1.0 / c1;
  float t = inv1 * c0;
  float dz = z - b.x;
  float e = fma(z, z, -fma(t, dz, b.y));
  float c3 = (c1 / det) * e;
  float c4 = fma(dz, inv1, -(t * c3));
  float k = (1.0 - fma(c3, b.y, c4 * b.x)) / c3;
  float p = c4 / c3;
  float root = sqrt(fma(p * p, 0.25, -k));
  float z2 = fma(p, -0.5, -root);
  float z3 = fma(p, -0.5, root);
  vec4 w = z3 < z ? vec4(z2, z, 1.0, 1.0) : z2 < z ? vec4(z, z2, 0.0, 1.0) : vec4(0.0);
  float n = b.y + fma(w.x, z3, -((z3 + w.x) * b.x));
  float s = 1.0 - clamp(fma(w.w, n / ((z - z2) * (z3 - w.y)), w.z), 0.0, 1.0);
  return valid ? clamp((s - bleed) / (1.0 - bleed), 0.0, 1.0) : 0.0;
}

// How much of the light reaches the duster at [world].
float reach(vec3 world) {
  vec3 toLight = Shadow.sShadowPosition - world;
  float d2 = fma(toLight.z, toLight.z, fma(toLight.y, toLight.y, toLight.x * toLight.x));
  if (d2 * (Shadow.sShadowInvRadius * Shadow.sShadowInvRadius) >= 1.0) return 0.0;
  vec3 L = inversesqrt(d2) * toLight;
  vec4 viewport = Shadow.sShadowViewport;
#ifdef DUSTER_SPOT
  float along = fma(L.z, Shadow.sShadowDirection.z, fma(L.y, Shadow.sShadowDirection.y, L.x * Shadow.sShadowDirection.x));
  if (0.0 >= along - Shadow.sShadowCosOuterAngle) return 0.0;
  vec4 m[4] = Shadow.sShadowMatrix0;
#else
  // The tetrahedron's face most toward the duster, and its quarter of the
  // map.
  float d0 = fma(-L.z, 0.816497, -L.y * -0.57735), d1 = fma(-L.z, -0.816497, -L.y * -0.57735);
  float d2_ = fma(-L.y, 0.57735, -L.x * -0.816497), d3 = fma(-L.y, 0.57735, -L.x * 0.816497);
  float most = max(d0, max(max(d3, d2_), d1));
  vec4 m[4];
  if (d0 == most) {
    viewport = vec4(viewport.xy * vec2(1.0, 0.5), fma(viewport.xy, vec2(0.0, 0.5), viewport.zw));
    m = Shadow.sShadowMatrix0;
  } else if (d1 == most) {
    viewport = vec4(viewport.xy * vec2(1.0, 0.5), viewport.zw);
    m = Shadow.sShadowMatrix1;
  } else if (d2_ == most) {
    viewport = vec4(viewport.x * 0.5, viewport.y, fma(viewport.x, 0.5, viewport.z), viewport.w);
    m = Shadow.sShadowMatrix2;
  } else {
    viewport = vec4(viewport.x * 0.5, viewport.yzw);
    m = Shadow.sShadowMatrix3;
  }
#endif
  vec4 p = fma(vec4(-toLight.z), m[2], fma(vec4(-toLight.x), m[0], vec4(-toLight.y) * m[1])) + m[3];
  vec3 at = p.xyz / vec3(max(p.w, 0.0001));
  vec2 uv = fma(clamp(at.xy, 0.0, 1.0), viewport.xy, viewport.zw);
  vec4 stored = textureLod(sampler2DArray(sBufferDusterVisibility, sBufferDusterVisibility_S), vec3(uv, float(Shadow.sShadowArrayIndex)), 3.0);
  return momentShadow(stored, at.z - Scene.sShadowMomentDepthBias.y, Scene.sShadowMomentDepthBias.x, Scene.sShadowLightBleedReduction);
}

void shaderMain() {
  g0[0] = 0u;
  uint id = gl_GlobalInvocationID.x;
  if (id < uint(Camera.sViewportInt.x)) {
    vec3 p = texelFetch(sBufferDusterData, int(id << 1u)).xyz;
    vec3 world = vec3(fma(p.z, Object.sWorldMatrix[0].z, fma(p.y, Object.sWorldMatrix[0].y, p.x * Object.sWorldMatrix[0].x)) + Object.sWorldMatrix[0].w,
                      fma(p.z, Object.sWorldMatrix[1].z, fma(p.y, Object.sWorldMatrix[1].y, p.x * Object.sWorldMatrix[1].x)) + Object.sWorldMatrix[1].w,
                      fma(p.z, Object.sWorldMatrix[2].z, fma(p.y, Object.sWorldMatrix[2].y, p.x * Object.sWorldMatrix[2].x)) + Object.sWorldMatrix[2].w);
    if (0.01 < reach(world)) atomicAdd(g0[0], 1u << (gl_LocalInvocationID.x & 31u));
  }
  memoryBarrierShared();
  barrier();
  if (gl_LocalInvocationID.x == 0u) u0.d[(gl_WorkGroupID.x << 2u) >> 2u] = g0[0];
}
