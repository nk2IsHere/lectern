// The light of glowing blocks in a scene that a look lights anew
// (mcsm_look's look_lamps.dart). A lamp has a bright core that falls off fast
// and a dim rest up to its reach, and a wide cone when it is in a wall. Its pool has the corners of a
// diamond, as light goes from block to block along the axes, and its colour is
// deeper towards the rim.
#include "bodies/lamp_beam.glsl"
uniform texture2DArray lamp_shadows;

uniform Lamps {
  // xy the cells across the screen per pixel, z the lamps and w the texels across
  // a face of a shadow map
  vec4 screen;
  // xyz the place and w one over the reach, below zero for a beam
  vec4 at[32];
  // rgb the light. In w the whole part is the cube of shadow maps with its
  // near plane in the fraction, or -1 without a shadow, less the radius of a
  // beam.
  vec4 colour[32];
  // xyz the direction of the lamp's faces. In w 1 for a lamp in a wall, and 2
  // more for one beside a light that the scene has for characters. A beam has 4
  // there, its lower end as its place and the way to the upper one in xyz.
  // The fraction is the share of its shadow that shows, 0.49 for all of it.
  vec4 facing[32];
  // xyz the powers of 2 by which the hue of a lamp gets deeper up to its reach
  vec4 deep[32];
  // The lamps of each cell of the view, a bit each. 16 by 9 cells cover the
  // screen and 12 follow each other in the depth.
  uvec4 cells[432];
}
glowing;

// The lamps that can reach the pixel at the view depth [away]. A step in the
// depth ends at the square root of 2 times the depth of the one before, and the
// first one at 1.4 units.
uint lampsAt(float away) {
  ivec2 at = clamp(ivec2(gl_FragCoord.xy * glowing.screen.xy), ivec2(0), ivec2(15, 8));
  int cell = (clamp(int(2.0 * log2(max(away, 1.0))), 0, 11) * 9 + at.y) * 16 + at.x;
  return glowing.cells[cell >> 2][cell & 3];
}

struct LampSum {
  half3 light;
  half3 specular;
  // The share of the baked light of lamps that these ones stand for
  half1 cover;
  // The share of them that a character hides
  half1 hidden;
  // The brightness on a side without relief, for the level of the light
  half1 flatLight;
};

// The share of the light of the lamp [i] that a place [d] away from it on the
// side [side] gets, by one compare with the face of its cube that the place is
// in. In y the part that a character takes. The place moves off its side by the
// width of a texel of the map, which a wall at a flat angle to the lamp needs
// against its own shadow.
vec2 lampOpen(int i, vec3 d, vec3 side) {
  float slot = glowing.colour[i].w;
  vec3 a = abs(d);
  d += side * (0.03 + 2.0 * max(a.x, max(a.y, a.z)) / glowing.screen.w);
  a = abs(d);
  int axis = a.x >= a.y && a.x >= a.z ? 0 : a.y >= a.z ? 1 : 2;
  float m = max(a[axis], 0.001), near = fract(slot) * 16.0, far = 1.0 / glowing.at[i].w + 1.0;
  if (m <= near) return vec2(1.0, 0.0);
  float size = glowing.screen.w;
  vec2 to = (vec2(d[(axis + 1) % 3], d[(axis + 2) % 3]) / m * 0.5 + 0.5) * size;
  ivec3 texel = ivec3(clamp(ivec2(to), ivec2(0), ivec2(int(size) - 1)), int(slot) * 6 + axis * 2 + (d[axis] < 0.0 ? 1 : 0));
  // The compare is a little nearer to the lamp, against a side that shades
  // itself.
  float z = far / (far - near) * (1.0 - near / max(m - 0.03, near));
  // What stands still and what moves have a map each. A room sends a little of
  // the light back into the shadow.
  float still = texelFetch(lamp_shadows, texel, 0).x, moving = texelFetch(lamp_shadows, texel + ivec3(0, 0, 48), 0).x;
  if (still < z) return vec2(0.12, 0.0);
  if (moving >= z) return vec2(1.0, 0.0);
  // A lamp is no point. A hand right before it hides only a part of it from a
  // far wall, where a point of light would draw a huge shadow.
  float caster = near / max(1.0 - moving * (far - near) / far, 0.0001);
  float hides = smoothstep(0.05, 0.2, caster / m);
  return vec2(mix(1.0, 0.12, hides), hides);
}

// The same for the pixel around that place. A side takes one compare, which
// makes the edge of a shadow blocky, or four over a pixel with the sides [dx]
// and [dy] that is larger than a texel. A character takes the mean of the parts
// of a texel with the sides [dx] and [dy].
vec2 lampAround(int i, vec3 d, vec3 dx, vec3 dy, vec3 side, bool character) {
  if (character) {
    vec2 open = vec2(0.0);
    for (int k = 0; k < LIT_PARTS; k++) {
      vec2 at = litPart(k);
      open += lampOpen(i, d + dx * at.x + dy * at.y, side);
    }
    return open / float(LIT_PARTS);
  }
  if (dot(dx, dx) + dot(dy, dy) <= 0.0) return lampOpen(i, d, side);
  dx *= 0.25;
  dy *= 0.25;
  return 0.25 * (lampOpen(i, d + dx + dy, side) + lampOpen(i, d + dx - dy, side) + lampOpen(i, d - dx + dy, side) +
                 lampOpen(i, d - dx - dy, side));
}

// The same with the share of the shadow that shows, as it comes and goes with
// the budget of the maps.
vec2 lampSeen(int i, vec3 d, vec3 dx, vec3 dy, vec3 side, bool character) {
  if (glowing.colour[i].w < 0.0) return vec2(1.0, 0.0);
  float share = min(fract(glowing.facing[i].w) * 2.05, 1.0);
  return mix(vec2(1.0, 0.0), lampAround(i, d, dx, dy, side, character), share);
}

// The lamps on the place [p] of a side [side] with the relief [soft]. A pixel
// with the sides [dx] and [dy] takes the mean of its shadows, or that of [p]
// alone where they are 0. A character has the sides of its texel there and the
// levels of its own shadows. The light itself is that of the place [lit], the
// middle of a larger cell. [away] is the depth of the pixel in the view.
LampSum sunlitLamps(float away, vec3 p, vec3 lit, vec3 dx, vec3 dy, vec3 side, half3 soft, half3 normal, vec3 toEye, half3 f0, float roughness, bool character) {
  // The rig of a character has the light of the lamps that the scene has a
  // light for, as far as that is not turned down.
  float beside = character ? 1.0 - min(sunlit.rig.x, 1.0) : 1.0;
  LampSum sum = LampSum(half3(0.0), half3(0.0), half1(0.0), half1(0.0), half1(0.0));
  // A glowing block is larger than a point, whose highlight would be a star. One
  // on a rough side is less than a hundredth of the light there.
  float gleam = 0.12 * (1.0 - smoothstep(0.6, 0.8, roughness));
  uint bits = lampsAt(away);
  half1 bare = half1(1.0), clear = half1(1.0);
  while (bits != 0u) {
    int i = findLSB(bits);
    bits &= bits - 1u;
    // The test of the distance takes half of the time of a lamp, thus it reads no
    // more than the place.
    vec4 at = glowing.at[i];
    bool beam = at.w < 0.0;
    vec3 to = at.xyz - lit;
    if (beam) to = beamPoint(at.xyz, glowing.facing[i].xyz, lit, side) - lit;
    float d2 = max(dot(to, to), 0.000001), over = inversesqrt(d2);
    float x = 0.4 * d2 * over + dot(abs(to), vec3(0.48));
    // The light of a wide beam starts at its edge.
    if (beam) x = max(x - beamRadius(at.xyz, glowing.facing[i].xyz, lit, -glowing.colour[i].w - 1.0), 0.0);
    x *= abs(at.w);
    if (x >= 1.0) continue;
    vec4 facing = glowing.facing[i];
    uint kind = uint(facing.w);
    vec3 l = to * over;
    float cone = 1.0;
    if ((kind & 1u) != 0u) {
      float c = clamp((dot(-l, facing.xyz) - 0.2588) / 0.4483, 0.0, 1.0);
      cone = c * c;
    }
    float near = 1.0 - x, cover = cone * clamp(1.6 * near, 0.0, 1.0);
    float front = dot(l, side), strength = near * near * (0.4 + 3.0 * near * near * near) * cone * smoothstep(0.0, 0.05, front);
    if ((kind & 2u) != 0u) strength *= beside;
    if (strength <= 0.0) {
      bare = half1(bare * (1.0 - 0.4 * cover));
      continue;
    }
    vec2 seen = lampSeen(i, p - glowing.at[i].xyz, dx, dy, side, character);
    float open = seen.x;
    clear = half1(clear * (1.0 - seen.y * cover));
    // A place in a lamp's shadow keeps more of the baked light, unless a
    // character throws it. The maps have the shadows of what stands still.
    bare = half1(bare * (1.0 - cover * mix(0.4, 1.0, max(open, seen.y))));
    // A wall keeps a lamp from a character. The own hair and arms take a part of
    // its light, which leaves a face readable.
    if (character) open = max(open + 0.88 * seen.y, 0.0) * sunlitSkin(1.0 - seen.y);
    if (open <= 0.0) continue;
    vec3 light = glowing.colour[i].rgb * exp2(glowing.deep[i].xyz * x) * (strength * open);
    // A wall right beside a lamp stays below white, with the lamp's colour.
    light /= 1.0 + 0.35 * max(light.r, max(light.g, light.b));
    // A lamp on a wall lights the wall around it too, as its flame is no
    // point and the room sends light back.
    sum.light += half3(light * mix(clamp(dot(l, soft), 0.0, 1.0), 1.0, 0.4));
    sum.flatLight += half1(dot(light, vec3(0.3, 0.59, 0.11)) * mix(clamp(front, 0.0, 1.0), 1.0, 0.4));
    if (gleam > 0.0) sum.specular += half3(gleam * light * sunlitHighlight(f0, roughness, normal, toEye, l));
  }
  sum.cover = half1(1.0 - bare);
  sum.hidden = half1(1.0 - clear);
  return sum;
}
