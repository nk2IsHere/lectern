// The light that reaches a point in the air. The including stage declares
// the shadow maps, the cascades and the lights.

const float MAP_SIDE = 1024.0;

// The visibility at the depth z of a texel of four moments, the inverse of
// the transform that the shadow maps store (Hamburger moment shadow
// mapping).
float momentVisible(vec4 stored, float z) {
  z -= cb0.bias.y;
  vec4 m = stored + vec4(-0.035956, 0.0, 0.0, 0.0);
  vec4 q = vec4(
    m.x * 0.222774 + m.y * 0.077197 + m.z * 0.792699 + m.w * 0.031942,
    m.x * 0.154968 + m.y * 0.139463 + m.z * 0.796342 + m.w * -0.172282,
    m.x * 0.145199 + m.y * 0.21202 + m.z * 0.725869 + m.w * -0.275801,
    m.x * 0.163127 + m.y * 0.259143 + m.z * 0.653909 + m.w * -0.337613);
  if (q.x < 0.000001) return 0.0;
  // The air behind a flat roof has moments without a variance, whose
  // determinant is 0 without a bias.
  vec4 b = mix(q, vec4(0.5), max(cb0.bias.x, 0.00006));
  float c0 = b.z - b.x * b.y;
  float c1 = b.y - b.x * b.x;
  float c2 = b.w - b.y * b.y;
  float det = c2 * c1 - c0 * c0;
  float inv1 = 1.0 / c1;
  float t = c0 * inv1;
  float dz = z - b.x;
  float c3 = (c1 / det) * (z * z - (t * dz + b.y));
  float c4 = dz * inv1 - t * c3;
  float k = (1.0 - (c3 * b.y + c4 * b.x)) / c3;
  float p = c4 / c3;
  float root = sqrt(p * p * 0.25 - k);
  float z2 = p * -0.5 - root;
  float z3 = p * -0.5 + root;
  vec4 w = z3 < z ? vec4(z2, z, 1.0, 1.0)
         : z2 < z ? vec4(z, z2, 0.0, 1.0) : vec4(0.0);
  float n = b.y + (w.x * z3 - (z3 + w.x) * b.x);
  float s = clamp(w.w * (n / ((z3 - w.y) * (z - z2))) + w.z, 0.0, 1.0);
  float seen = clamp((1.0 - s - cb0.bias.z) / (1.0 - cb0.bias.z), 0.0, 1.0);
  return isnan(s) ? step(z, b.x) : seen;
}

float mapVisible(vec2 uv, float layer, float z, float lod) {
  return momentVisible(
    textureLod(sampler2DArray(shadowMaps, s1), vec3(uv, layer), lod), z);
}

// The place of p in the key light's shadow maps, xyz in the cascade w. w is
// -1 for a point that no cascade covers.
vec4 cascadeAt(vec3 p, float viewDepth, out float scale) {
  int count = int(cb0.sun.w);
  vec4 at = vec4(p, 1.0);
  for (int c = 0; c < count; c++) {
    vec4 ru = texelFetch(shadowCascades, c * 13 + 4);
    vec3 s = vec3(dot(at, ru), dot(at, texelFetch(shadowCascades, c * 13 + 5)),
                  dot(at, texelFetch(shadowCascades, c * 13 + 6)));
    scale = length(ru.xyz);
    if (min(min(s.x, s.y), s.z) >= 0.0 && max(max(s.x, s.y), s.z) <= 1.0) {
      return vec4(s, float(c));
    }
    // The cascades may start behind the nearest surface. The air before it
    // takes the nearest place of the first one.
    if (c == 0 && viewDepth < texelFetch(shadowCascades, 0).x * cb0.right.w) {
      return vec4(clamp(s, 0.0, 1.0), 0.0);
    }
  }
  return vec4(0.0, 0.0, 0.0, -1.0);
}

float cascadeLayer(float cascade) {
  return float((cb0.layers.x >> uint(cascade * 6.0)) & 63u);
}

// The place in the shadow map of light i for the offset from the light in
// from, xyz in its layer w. w is -1 for a light without a map.
vec4 lightMapAt(int i, vec3 from, bool spot) {
  uvec4 info = lights.places[i];
  uint layer = info.z & 0xffu;
  if (layer == 255u) return vec4(0.0, 0.0, 0.0, -1.0);
  const float S = 0.000015259022, H = 0.000007629511;
  vec2 lo = vec2(info.xy & 0xffffu), hi = vec2(info.xy >> 16);
  uvec4 a = lights.matrices[i * 2], b = lights.matrices[i * 2 + 1];
  vec4 at = vec4(from, 1.0), atlas, uvzw;
  if (spot) {
    uvzw = vec4(dot(at, halves(a.xy)), dot(at, halves(a.zw)),
                dot(at, halves(b.xy)), dot(at, halves(b.zw)));
    atlas = vec4(lo.x, hi.x, lo.y, hi.y) * S;
  } else {
    // The face of the tetrahedron that the point lies in.
    vec4 faces = vec4(from.z * 0.816497 + from.y * -0.57735,
                      from.z * -0.816497 + from.y * -0.57735,
                      from.y * 0.57735 + from.x * -0.816497,
                      from.y * 0.57735 + from.x * 0.816497);
    float most = max(max(faces.x, faces.y), max(faces.z, faces.w));
    int face = faces.x == most ? 0 : faces.y == most ? 1 : faces.z == most ? 2 : 3;
    uvec2 row = face == 0 ? a.xy : face == 1 ? a.zw : face == 2 ? b.xy : b.zw;
    uvzw = vec4(dot(at, cb0.faces[face * 3]), dot(at, cb0.faces[face * 3 + 1]),
                dot(at, halves(row)), dot(at, cb0.faces[face * 3 + 2]));
    atlas = face == 0 ? vec4(lo.x * S, hi.x * H, lo.y * S, hi.x * H + hi.y * S)
          : face == 1 ? vec4(lo.x * S, hi.x * H, lo.y * S, hi.y * S)
          : face == 2 ? vec4(lo.x * H, hi.x * S, lo.y * S + lo.x * H, hi.y * S)
          : vec4(lo.x * H, hi.x * S, lo.y * S, hi.y * S);
  }
  vec3 s = uvzw.xyz / max(uvzw.w, 0.0001);
  return vec4(clamp(s.xy, 0.0, 1.0) * atlas.xy + atlas.zw, s.z, float(layer));
}
