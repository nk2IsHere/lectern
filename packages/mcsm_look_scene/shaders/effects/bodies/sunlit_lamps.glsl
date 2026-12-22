// The light of glowing blocks in a scene that a look lights anew
// (mcsm_look's look_lamps.dart). The numbers are those of the block lights of
// the clustered scenes: a falloff of the power 2 up to the lamp's reach and a
// wide cone for a lamp in a wall.
uniform texture2DArray lamp_shadows;

uniform Lamps {
  // xy the tiles of the screen per pixel, z the lamps and w the texels across
  // a face of a shadow map
  vec4 screen;
  // xyz the place and w one over the reach
  vec4 at[32];
  // rgb the light. In w the whole part is the cube of shadow maps with its
  // near plane in the fraction, or -1 without a shadow.
  vec4 colour[32];
  // xyz the direction of the lamp's faces. In w 1 for a lamp in a wall, and 2
  // more for one beside a light that the scene has for characters
  vec4 facing[32];
  // The lamps of each tile, a bit each, 16 tiles in a row
  uvec4 tiles[36];
}
glowing;

struct LampSum {
  vec3 light;
  vec3 specular;
  // The share of the baked light of lamps that these ones stand for
  float cover;
};

// Whether the lamp [i] lights a place [d] away from it, by one compare with
// the face of its cube that the place is in.
float lampOpen(int i, vec3 d) {
  float slot = glowing.colour[i].w;
  if (slot < 0.0) return 1.0;
  vec3 a = abs(d);
  int axis = a.x >= a.y && a.x >= a.z ? 0 : a.y >= a.z ? 1 : 2;
  float m = max(a[axis], 0.001), near = fract(slot) * 16.0, far = 1.0 / glowing.at[i].w + 1.0;
  if (m <= near) return 1.0;
  float size = glowing.screen.w;
  vec2 to = (vec2(d[(axis + 1) % 3], d[(axis + 2) % 3]) / m * 0.5 + 0.5) * size;
  ivec3 texel = ivec3(clamp(ivec2(to), ivec2(0), ivec2(int(size) - 1)), int(slot) * 6 + axis * 2 + (d[axis] < 0.0 ? 1 : 0));
  // The compare is a little nearer to the lamp, against a side that shades
  // itself.
  float z = far / (far - near) * (1.0 - near / max(m - 0.03, near));
  return texelFetch(lamp_shadows, texel, 0).x < z ? 0.0 : 1.0;
}

// The lamps on the place [p] of a side [side] with the relief [soft]. A
// character takes the steps of its own shadows and leaves out lamps that the
// scene has a light for.
LampSum sunlitLamps(vec3 p, vec3 side, vec3 soft, vec3 normal, vec3 toEye, vec3 f0, float roughness, bool character) {
  LampSum sum = LampSum(vec3(0.0), vec3(0.0), 0.0);
  ivec2 tile = clamp(ivec2(gl_FragCoord.xy * glowing.screen.xy), ivec2(0), ivec2(15, 8));
  int word = tile.y * 16 + tile.x;
  uint bits = glowing.tiles[word >> 2][word & 3];
  float bare = 1.0;
  while (bits != 0u) {
    int i = findLSB(bits);
    bits &= bits - 1u;
    vec3 to = glowing.at[i].xyz - p;
    float far = length(to), x = far * glowing.at[i].w;
    if (x >= 1.0) continue;
    vec3 l = to / max(far, 0.001);
    vec4 facing = glowing.facing[i];
    float cone = 1.0;
    if (mod(facing.w, 2.0) > 0.5) {
      float c = clamp((dot(-l, facing.xyz) - 0.2588) / 0.4483, 0.0, 1.0);
      cone = c * c;
    }
    bare *= 1.0 - cone * clamp(1.6 * (1.0 - x), 0.0, 1.0);
    float front = dot(l, side), strength = (1.0 - x) * (1.0 - x) * cone * smoothstep(0.0, 0.05, front);
    if (strength <= 0.0 || character && facing.w > 1.5) continue;
    float open = lampOpen(i, p + side * 0.04 - glowing.at[i].xyz);
    if (character) open = sunlitSkin(open);
    if (open <= 0.0) continue;
    vec3 light = glowing.colour[i].rgb * (strength * open);
    // A lamp on a wall lights the wall around it too, as its flame is no
    // point and the room sends light back.
    sum.light += light * mix(clamp(dot(l, soft), 0.0, 1.0), 1.0, 0.4);
    // A glowing block is larger than a point, whose highlight would be a star.
    sum.specular += 0.12 * light * sunlitHighlight(f0, roughness, normal, toEye, l);
  }
  sum.cover = 1.0 - bare;
  return sum;
}
