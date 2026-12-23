// The light of the surroundings that contact leaves a place, from the ambient
// occlusion of post/view_occlusion.frag. A texel of a surface has one value and
// there are a few steps from the seam of two things to the open, which draws
// the dark of a corner in pixels.
const float OPEN_STEPS = 4.0;

// The open share of the texel whose middle is [middle] pixels away. [depth] is
// that of the pixel and [scale] the pixels of the view to a side of one of the
// occlusion. Only its pixels on the same side count. The middle of a texel that
// something covers has the value of the pixel.
float viewOpen(vec2 middle, float depth, float scale) {
  vec2 turn = vec2(dFdx(depth), dFdy(depth));
  ivec2 last = textureSize(view_occlusion, 0) - 1;
  for (int turnOf = 0; turnOf < 2; turnOf++) {
    vec2 at = (gl_FragCoord.xy + middle - 0.5) / scale, base = floor(at), part = at - base;
    float there = max(depth + dot(turn, middle), 0.01), sum = 0.0, all = 0.0;
    for (int i = 0; i < 4; i++) {
      ivec2 to = ivec2(i & 1, i >> 1);
      vec4 c = texelFetch(view_occlusion, clamp(ivec2(base) + to, ivec2(0), last), 0);
      float z = exp2(dot(c.yz, vec2(255.0, 1.0)) / 255.0 * 16.0) - 1.0;
      vec2 near = mix(1.0 - part, part, vec2(to));
      float weight = (near.x * near.y + 0.001) * step(abs(z - there), 0.02 * there + 0.02);
      sum += c.x * weight;
      all += weight;
    }
    if (all > 0.0) return sum / all;
    middle = vec2(0.0);
  }
  return 1.0;
}

// A number from -0.5 to 0.5 for the texel [at]. With it a wide seam ends in
// single texels. Without it the steps draw rings like the lines of a map on a
// large even wall. Texels under a pixel in size have none, since they flicker.
float contactGrain(vec2 at, float footprint) {
  uvec2 t = uvec2(ivec2(floor(at)));
  uint h = t.x * 1597334677u ^ t.y * 3812015801u;
  h = (h ^ (h >> 15u)) * 2246822519u;
  return (float(h >> 24u) / 255.0 - 0.5) * clamp(2.0 - 2.0 * footprint, 0.0, 1.0);
}

// The factor of the light for the open share [open]. It is 0.22 at a seam and
// its power is [strength]. [grain] moves the texel towards the next step.
float contactLight(float open, float strength, float grain) {
  float dark = clamp((0.96 - open) / 0.27, 0.0, 1.0) * OPEN_STEPS;
  dark = clamp(dark + grain * min(dark * 2.0, 1.4), 0.0, OPEN_STEPS);
  dark = (floor(dark) + smoothstep(0.35, 0.65, fract(dark))) / OPEN_STEPS;
  return pow(1.0 - 0.78 * dark, strength);
}

#if BOUNCE
// Returns true for a cell of the bounce light that is a block.
bool blockAt(ivec3 c) {
  if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ivec3(cb4.voxelCounts.xyz)))) return false;
  return texelFetch(giCells, c, 0).x >> 26 != 0u;
}

// The open share of the place [p] on the side [n] by the blocks that stand on
// the plane of the side around it. They count out of the view and behind a
// ledge too, unlike what the depth shows. Cells of two blocks are too coarse.
float blockOpen(vec3 p, vec3 n) {
  float size = cb4.voxelOrigin.w;
  vec3 a = abs(n);
  int axis = a.x > 0.9 ? 0 : a.y > 0.9 ? 1 : a.z > 0.9 ? 2 : 3;
  if (axis == 3 || size <= 0.0 || size > 1.5) return 1.0;
  int u = (axis + 1) % 3, v = (axis + 2) % 3;
  vec3 at = (p - cb4.voxelOrigin.xyz) / size + n * 0.3;
  ivec3 c = ivec3(floor(at));
  if (blockAt(c)) return 1.0;
  vec2 part = fract(vec2(at[u], at[v]));
  float least = 1.0;
  for (int i = 0; i < 9; i++) {
    ivec2 o = ivec2(i % 3, i / 3) - 1;
    if (i == 4) continue;
    vec2 way = mix(mix(vec2(0.0), part, lessThan(o, ivec2(0))), 1.0 - part, greaterThan(o, ivec2(0))) * size;
    float far = length(way);
    if (far >= least) continue;
    ivec3 q = c;
    q[u] += o.x;
    q[v] += o.y;
    if (blockAt(q)) least = far;
  }
  return 1.0 - 0.35 * clamp(1.0 - least / 0.95, 0.0, 1.0);
}
#endif
