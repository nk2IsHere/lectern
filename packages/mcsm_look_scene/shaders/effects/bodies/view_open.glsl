// The light of the surroundings that contact leaves a place, from the ambient
// occlusion of post/view_occlusion.frag. A texel of a surface has one value,
// which draws the dark of a corner in pixels.

#include "bodies/half.glsl"

// The depth that a texel [c] of the occlusion holds.
float viewDepth(half4 c) { return exp2(dot(vec2(c.yz), vec2(255.0, 1.0)) / 255.0 * 16.0) - 1.0; }

// The open share at the place [way] pixels away on the plane of the pixel and in
// y how sure it is, 0 where the view shows something else there. [turn] is the
// slope of the depth and [scale] the pixels of the view to a side of one of the
// occlusion. The way holds for a view without perspective. The depth there
// gives the true one, which is the same place for every pixel of a texel.
half2 openAt(vec2 way, float depth, vec2 turn, float scale) {
  ivec2 last = textureSize(view_occlusion, 0) - 1;
  float there = max(depth + dot(turn, way), 0.01);
  vec2 at = (gl_FragCoord.xy + way * depth / there - 0.5) / scale, base = floor(at);
  half2 part = half2(at - base);
  half1 sum = half1(0.0), all = half1(0.0);
  float off = 0.006 * there + 0.012 + 0.75 * scale * (abs(turn.x) + abs(turn.y));
  for (int i = 0; i < 4; i++) {
    ivec2 to = ivec2(i & 1, i >> 1);
    half4 c = half4(texelFetch(view_occlusion, clamp(ivec2(base) + to, ivec2(0), last), 0));
    half2 near = mix(half1(1.0) - part, part, half2(to));
    half1 weight = half1((near.x * near.y + 0.001) * (1.0 - smoothstep(0.8, 1.2, abs(viewDepth(c) - there) / off)));
    sum += c.x * weight;
    all += weight;
  }
  return half2(sum / max(all, 0.0001), all > 0.01 ? 1.0 : 0.0);
}

// The open share of the texel of [g]. [depth] is that of the pixel. The middle
// of a texel can be behind another thing, which [hidden] tells. The mean of the
// other places in the texel that the view shows is for the whole texel then. A
// strip that shows none of them has its own place.
float viewOpen(LitGrid g, float depth, float scale, out bool hidden) {
  vec2 turn = vec2(dFdx(depth), dFdy(depth)), to = litToMiddle(g);
  half2 open = openAt(litWay(g, to), depth, turn, scale);
  hidden = open.y <= 0.0;
  if (!hidden) return open.x;
  open = half2(0.0);
  for (int i = 0; i < LIT_PARTS; i++) {
    half2 at = openAt(litWay(g, to + litPart(i)), depth, turn, scale);
    open += half2(at.x * at.y, at.y);
  }
  if (open.y > 0.0) return open.x / open.y;
  open = openAt(vec2(0.0), depth, turn, scale);
  return open.y > 0.0 ? open.x : 1.0;
}

// The factor of the light for the open share [open]. It is 0.38 at a seam and
// its power is [strength]. The values between are even, since steps draw rings
// on a large plain wall. The texels alone cut them into pixels.
float contactLight(float open, float strength) {
  float dark = clamp((0.94 - open) / 0.44, 0.0, 1.0);
  return pow(1.0 - 0.62 * dark, strength);
}

#if BOUNCE
// Returns the word of a cell of the bounce light. It has the open sides of a
// block from bit 26 on. A cell without them has a bit for each of the 26 cells
// around it, 1 for a block, along x first, then y and z.
uint cellAt(ivec3 c) {
  if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ivec3(cb4.voxelCounts.xyz)))) return 0u;
  return texelFetch(giCells, c, 0).x;
}

// The open share of the place [p] on the side [n] by the blocks that stand on
// the plane of the side around it. They count out of the view and behind a
// ledge too, unlike what the depth shows. Cells of two blocks are too coarse.
// [own] is the place of the pixel. It counts where the middle of its texel is
// inside of a block that stands on the plane, whose foot would be a bright line.
// A cell can reach past the side of its block. A place in this rim is at the foot
// when the view shows that the block hides the middle of its texel ([hidden]).
// Such a rim would also be a bright line between the shade and the seam. The
// occlusion of the view has the shade of a foot that it shows. [g] and [depth]
// are those of the pixel and [scale] is that of the occlusion.
float blockOpen(vec3 p, vec3 own, vec3 n, bool hidden, LitGrid g, float depth, float scale) {
  vec2 turn = vec2(dFdx(depth), dFdy(depth));
  float size = cb4.voxelOrigin.w;
  vec3 a = abs(n);
  int axis = a.x > 0.9 ? 0 : a.y > 0.9 ? 1 : a.z > 0.9 ? 2 : 3;
  if (axis == 3 || size <= 0.0 || size > 1.5) return 1.0;
  int u = (axis + 1) % 3, v = (axis + 2) % 3;
  vec3 at = (p - cb4.voxelOrigin.xyz) / size + n * 0.3;
  uint word = cellAt(ivec3(floor(at)));
  if (word >> 26 != 0u) {
    at = (own - cb4.voxelOrigin.xyz) / size + n * 0.3;
    word = cellAt(ivec3(floor(at)));
  }
  ivec3 c = ivec3(floor(at));
  vec2 part = fract(vec2(at[u], at[v]));
  if (word >> 26 != 0u) {
    ivec3 past = c;
    vec2 rim = min(part, 1.0 - part) * size;
    int side = rim.x < rim.y ? u : v;
    past[side] += at[side] - float(c[side]) < 0.5 ? -1 : 1;
    return hidden && min(rim.x, rim.y) < 0.15 && cellAt(past) >> 26 == 0u ? 0.65 : 1.0;
  }
  if (word == 0u) return 1.0;
  // The bits of the cells one step along the two axes of the side, from that of
  // the cell itself. The bit of the middle is left out, thus the ones after it
  // are one lower.
  int du = u == 0 ? 1 : u == 1 ? 3 : 9, dv = v == 0 ? 1 : v == 1 ? 3 : 9;
  ivec4 sides = 13 + ivec4(-du, du, -dv, dv);
  ivec4 corners = 13 + ivec4(-du - dv, du - dv, -du + dv, du + dv);
  half4 besides = half4(uvec4(word) >> uvec4(sides - ivec4(greaterThan(sides, ivec4(13)))) & 1u);
  half4 across = half4(uvec4(word) >> uvec4(corners - ivec4(greaterThan(corners, ivec4(13)))) & 1u);
  half4 way = half4(vec4(part.x, 1.0 - part.x, part.y, 1.0 - part.y) * size);
  half4 ways = way * way;
  half4 slant = sqrt(half4(ways.x + ways.z, ways.y + ways.z, ways.x + ways.w, ways.y + ways.w));
  way = mix(half4(1.0), way, besides);
  slant = mix(half4(1.0), slant, across);
  half1 least = half1(1.0);
  half2 foot = half2(0.0);
  for (int i = 0; i < 4; i++) {
    half1 sign = half1((i & 1) == 0 ? -1.0 : 1.0), along = half1((i & 2) == 0 ? -1.0 : 1.0);
    if (way[i] < least) {
      least = way[i];
      foot = i < 2 ? half2(sign * way[i], half1(0.0)) : half2(half1(0.0), sign * way[i]);
    }
    if (slant[i] < least) {
      least = slant[i];
      foot = half2(vec2(sign, along) * vec2((i & 1) == 0 ? part.x : 1.0 - part.x, (i & 2) == 0 ? part.y : 1.0 - part.y) * size);
    }
  }
  float open = 1.0 - 0.35 * clamp(1.0 - least / 0.6, 0.0, 1.0);
  if (open >= 1.0 || g.turned == 0.0) return open;
  vec3 there = p - own;
  there[u] += foot.x;
  there[v] += foot.y;
  vec2 texels = vec2(dot(there, g.u) / dot(g.u, g.u), dot(there, g.v) / dot(g.v, g.v));
  return mix(open, 1.0, openAt(litWay(g, texels), depth, turn, scale).y);
}
#endif
