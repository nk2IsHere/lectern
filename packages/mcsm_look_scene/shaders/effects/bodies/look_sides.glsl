// The light of the surroundings on the open sides of a scene's cells, which a
// build-time mod's look keeps in textures (BounceLight). A cell is a half, one
// or two units wide, lines up with the blocks and lies just inside of a
// surface. It needs the block Probes, whose voxelOrigin and voxelCounts place
// the cells. A surface reads the look's own numbers in the place of the rows
// that turn the rays of the probes.
#include "bodies/half.glsl"

const int SIDES_ROW = 2048;

// rgb the hue of the sky's light at the brightness 1 and w the share by which a
// place in the open takes it
#define BOUNCE_SKY cb4.rayRotation[0]
// How much of this light the scene has, from 0 for that of the scene itself
#define BOUNCE_IN cb4.rayRotation[1].x
// The lowest and the highest place with the whole of this light, and the units
// behind them in which it ends
#define BOUNCE_LOW cb4.rayRotation[1].yzw
#define BOUNCE_HIGH cb4.rayRotation[2].xyz
#define BOUNCE_ENDS cb4.rayRotation[2].w

// How much of this light the place [p] has. Outside of the cells nothing is
// known of the walls around it, thus the light of the scene itself comes back.
// Where the cells end in the middle of a wall it does so in front of that place,
// as a wall without cells has no light at all.
float bounceAt(vec3 p) {
  if (BOUNCE_IN <= 0.0) return 0.0;
  vec3 past = max(BOUNCE_LOW - p, p - BOUNCE_HIGH);
  return BOUNCE_IN * (1.0 - smoothstep(0.0, BOUNCE_ENDS, max(past.x, max(past.y, past.z))));
}

// Returns the number of side [k] of cell [c], or -1 for a cell without that side.
int sideOf(ivec3 c, int k) {
  if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ivec3(cb4.voxelCounts.xyz)))) return -1;
  uint word = texelFetch(giCells, c, 0).x, open = word >> 26;
  return (open >> k & 1u) == 0u ? -1 : int(word & 0x3ffffffu) + bitCount(open & ((1u << k) - 1u));
}

// The light that comes to a surface at [p] that faces along [n], as the
// brightness of a white side, and in w how sure it is. It is smooth between the
// middles of the cells of one plane. A surface with a lightmap leaves out the
// lamps that the lightmap holds. [sky] is the share of the open in what the
// surface sees.
vec4 sideLight(vec3 p, vec3 n, out float sky) {
  vec3 at = (p - cb4.voxelOrigin.xyz) / cb4.voxelOrigin.w - n * 0.3;
  half4 all = half4(0.0);
  half1 asked = half1(0.0), seen = half1(0.0);
  for (int axis = 0; axis < 3; axis++) {
    half1 facing = half1(n[axis] * n[axis]);
    if (facing < 0.02) continue;
    asked += facing;
    int k = axis * 2 + (n[axis] < 0.0 ? 1 : 0);
    int u = (axis + 1) % 3, v = (axis + 2) % 3;
    vec2 to = vec2(at[u], at[v]) - 0.5, part = fract(to);
    ivec3 c = ivec3(floor(at));
    c[u] = int(floor(to.x));
    c[v] = int(floor(to.y));
    half4 scene = half4(0.0);
    half1 open = half1(0.0);
    // The reads of one kind come together, as they would else wait for each
    // other. A cell without the side adds nothing.
    int found[4];
    for (int i = 0; i < 4; i++) {
      ivec3 q = c;
      q[u] += i & 1;
      q[v] += i >> 1;
      found[i] = sideOf(q, k);
    }
    for (int i = 0; i < 4; i++) {
      int side = max(found[i], 0);
      ivec2 texel = ivec2(side % SIDES_ROW, side / SIDES_ROW);
      half4 light = half4(texelFetch(giSides, texel, 0));
      vec2 near = mix(1.0 - part, part, vec2(i & 1, i >> 1));
      half1 w = half1(found[i] < 0 || light.w < 0.5 ? 0.0 : near.x * near.y);
#if LIGHTMAP
      light.rgb = half3(max(light.rgb - texelFetch(giSidesLamps, texel, 0).rgb, vec3(0.0)));
#endif
      scene += half4(light.rgb, half1(1.0)) * w;
      open += (light.w - half1(1.0)) * w;
    }
    if (scene.w <= 0.01) continue;
    all += half4(scene.rgb / scene.w, half1(1.0)) * facing;
    seen += open / scene.w * facing;
  }
  sky = seen / max(all.w, 0.01);
  return all.w > 0.0 ? vec4(all.rgb / all.w, min(float(all.w / asked), 1.0)) : vec4(0.0);
}
