// The rays through the cells of a scene (bounce_grid.dart). It needs the block
// Probes for the place of the cells and the block Bounce.
layout(std430) readonly buffer RawVoxels {
  uint words[];
} voxels;

const uint GLASS = 0x3ffffffu;
const ivec3 SIDES[6] = ivec3[6](ivec3(1, 0, 0), ivec3(-1, 0, 0), ivec3(0, 1, 0), ivec3(0, -1, 0), ivec3(0, 0, 1), ivec3(0, 0, -1));

// What a ray meets. [away] is the way in cells, negative for the sky. [side] is
// the number of the open side, negative for one that has none. [tint] is the
// colour of the panes on the way.
struct Meets {
  float away;
  int side;
  uint mark;
  vec3 tint;
};

uint markWord(uint mark, uint at) { return voxels.words[cb0.cells.x + (mark - 1u) * 2u + at]; }

vec3 markColour(uint word) {
  vec3 root = vec3(float(word & 255u), float((word >> 8) & 255u), float((word >> 16) & 255u)) / 255.0;
  return root * root;
}

// Follows a ray from [start] along [dir], both in cells, for at most [most]
// cells.
Meets marchCells(vec3 start, vec3 dir, float most) {
  Meets m = Meets(-1.0, -1, 0u, vec3(1.0));
  ivec3 n = ivec3(cb4.voxelCounts.xyz);
  vec3 inverse = 1.0 / mix(dir, vec3(1e-6), lessThan(abs(dir), vec3(1e-6)));
  // The free way of a cell counts along the axes, thus a slanted ray goes farther.
  float t = 0.0, reach = 1.0 / max(abs(dir.x), max(abs(dir.y), abs(dir.z)));
  ivec3 pane = ivec3(-9);
  for (int i = 0; i < 320; i++) {
    vec3 p = start + dir * t;
    ivec3 c = ivec3(floor(p));
    if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, n))) return m;
    uint word = voxels.words[c.x + n.x * (c.y + n.y * c.z)];
    uint away = word & 255u;
    if (away == 0u) {
      uint mark = word >> 8;
      if (mark == 0u) {
        // Inside of a closed part.
        m.away = t;
        return m;
      }
      uint sides = markWord(mark, 1u);
      if (sides != GLASS) {
        // The side through which the ray came.
        vec3 enter = (vec3(c) + step(dir, vec3(0.0)) - start) * inverse;
        int axis = enter.x > enter.y ? (enter.x > enter.z ? 0 : 2) : (enter.y > enter.z ? 1 : 2);
        int k = axis * 2 + (dir[axis] > 0.0 ? 1 : 0);
        uint open = sides >> 26;
        m.away = t;
        m.mark = mark;
        if ((open >> k & 1u) != 0u) m.side = int((sides & GLASS) + uint(bitCount(open & ((1u << k) - 1u))));
        return m;
      }
      // A pane of one or two cells tints the light once.
      if (any(greaterThan(abs(c - pane), ivec3(1)))) {
        vec3 colour = sqrt(markColour(markWord(mark, 0u)));
        m.tint *= mix(vec3(1.0), colour / max(max(colour.r, colour.g), max(colour.b, 0.01)), 0.9) * 0.9;
      }
      pane = c;
      away = 1u;
    }
    if (away > 1u) {
      t += float(away - 1u) * reach;
    } else {
      vec3 next = (floor(p) + step(vec3(0.0), dir) - p) * inverse;
      t += max(min(next.x, min(next.y, next.z)), 0.0) + 1e-3;
    }
    if (t >= most) return m;
  }
  return m;
}

vec3 bounceSky(vec3 d) {
  vec3 sky = mix(cb0.horizon.rgb, cb0.zenith.rgb, smoothstep(0.0, 0.6, d.y));
  return mix(cb0.ground.rgb, sky, smoothstep(-0.05, 0.05, d.y));
}

// The brightness that lamp [i] gives a white side at [p] that faces it, without
// its shadow. [towards] is the direction and [away] the way to it.
vec3 lampAt(int i, vec3 p, out vec3 towards, out float away) {
  vec4 place = cb0.lamps[4 * i], colour = cb0.lamps[4 * i + 1];
  vec4 way = cb0.lamps[4 * i + 2], cone = cb0.lamps[4 * i + 3];
  if (way.w > 1.5) {
    towards = -way.xyz;
    away = 1e5;
    return colour.rgb * cb0.strength.x;
  }
  vec3 d = place.xyz - p;
  away = max(length(d), 1e-3);
  towards = d / away;
  if (away >= place.w) return vec3(0.0);
  // A falloff of 0 has no value right at the end of the reach.
  float falls = pow(max(1.0 - away / place.w, 1e-5), colour.w);
  if (way.w > 0.5) {
    float c = clamp((dot(-towards, way.xyz) - cone.y) * cone.x, 0.0, 1.0);
    falls *= c * c;
  }
  return colour.rgb * (falls * (cone.z > 0.5 ? cb0.strength.z : cb0.strength.y));
}

// The share of the light that comes to [p] from the lamp [towards] it. A lamp
// stands in its block, which must not hide it.
vec3 lampSeen(vec3 p, vec3 towards, float away) {
  const float block = 1.2;
  if (away <= block) return vec3(1.0);
  float cell = cb4.voxelOrigin.w;
  Meets m = marchCells((p - cb4.voxelOrigin.xyz) / cell, towards, min(away - block, 1e4) / cell);
  return m.away < 0.0 ? m.tint : vec3(0.0);
}

// The place of side [i] in the textures of the sides.
ivec2 sideTexel(int i) {
  int row = int(cb0.cells.w);
  return ivec2(i % row, i / row);
}

// The light [v], or none for one that is no number or beyond every lamp. The
// rays would carry it from side to side through the whole scene, for good.
vec3 soundLight(vec3 v) { return all(lessThan(v, vec3(4096.0))) ? max(v, vec3(0.0)) : vec3(0.0); }

// Whether side [i] has light in the textures.
bool sideWritten(int i) { return i >= 0 && float(i) < cb0.turn.y; }

// Four numbers from 0 to 1 for the side [i] in the update [turn].
vec4 sideNoise(uint i, float turn) {
  uint h = i * 0x9E3779B1u;
  h ^= h >> 15;
  h *= 0x85EBCA77u;
  h ^= h >> 13;
  vec4 own = vec4(float(h & 0xffffu), float(h >> 16), float(h * 0xC2B2AE3Du >> 16), float(h * 0x27D4EB2Fu >> 16)) / 65536.0;
  return fract(own + turn * vec4(0.7548776662, 0.5698402910, 0.6180339887, 0.3819660113));
}
