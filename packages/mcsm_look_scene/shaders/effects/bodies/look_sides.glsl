// The light of the surroundings on the open sides of a scene's cells, which a
// build-time mod's look keeps in textures (BounceLight). A cell is a half, one
// or two units wide, lines up with the blocks and lies just inside of a
// surface. It needs the block Probes, whose voxelOrigin and voxelCounts place
// the cells. A surface reads the look's own numbers in the place of the rows
// that turn the rays of the probes.
const int SIDES_ROW = 2048;

// rgb the hue of the sky's light at the brightness 1 and w the share by which a
// place in the open takes it
#define BOUNCE_SKY cb4.rayRotation[0]
// How much of this light the scene has, from 0 for that of the scene itself
#define BOUNCE_IN cb4.rayRotation[1].x

// How much of this light the place [p] has. Outside of the cells nothing is
// known of the walls around it, thus the light of the scene itself comes back
// within a few units.
float bounceAt(vec3 p) {
  if (BOUNCE_IN <= 0.0) return 0.0;
  vec3 at = p - cb4.voxelOrigin.xyz, past = max(-at, at - cb4.voxelCounts.xyz * cb4.voxelOrigin.w);
  return BOUNCE_IN * (1.0 - smoothstep(0.0, 4.0, max(past.x, max(past.y, past.z))));
}

// Adds the light of side [k] of cell [c] by the weight [w]. A cell without that
// side adds nothing.
void addSide(ivec3 c, int k, float w, inout vec4 scene, inout vec3 lamps, inout float sky) {
  if (w <= 0.0 || any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ivec3(cb4.voxelCounts.xyz)))) return;
  uint word = texelFetch(giCells, c, 0).x, open = word >> 26;
  if ((open >> k & 1u) == 0u) return;
  int side = int(word & 0x3ffffffu) + bitCount(open & ((1u << k) - 1u));
  ivec2 texel = ivec2(side % SIDES_ROW, side / SIDES_ROW);
  vec4 light = texelFetch(giSides, texel, 0);
  if (light.w < 0.5) return;
  scene += vec4(light.rgb, 1.0) * w;
  sky += (light.w - 1.0) * w;
#if !LIGHTMAP
  lamps += texelFetch(giSidesLamps, texel, 0).rgb * w;
#endif
}

// The light that comes to a surface at [p] that faces along [n], as the
// brightness of a white side, and in w how sure it is. It is smooth between the
// middles of the cells of one plane. A surface with a lightmap leaves out the
// lamps that the lightmap holds. [sky] is the share of the open in what the
// surface sees.
vec4 sideLight(vec3 p, vec3 n, out float sky) {
  vec3 at = (p - cb4.voxelOrigin.xyz) / cb4.voxelOrigin.w - n * 0.3;
  vec4 all = vec4(0.0);
  sky = 0.0;
  for (int axis = 0; axis < 3; axis++) {
    float facing = n[axis] * n[axis];
    if (facing < 0.02) continue;
    int k = axis * 2 + (n[axis] < 0.0 ? 1 : 0);
    int u = (axis + 1) % 3, v = (axis + 2) % 3;
    vec2 to = vec2(at[u], at[v]) - 0.5, part = fract(to);
    ivec3 c = ivec3(floor(at));
    c[u] = int(floor(to.x));
    c[v] = int(floor(to.y));
    vec4 scene = vec4(0.0);
    vec3 lamps = vec3(0.0);
    float open = 0.0;
    for (int i = 0; i < 4; i++) {
      ivec2 o = ivec2(i & 1, i >> 1);
      vec2 near = mix(1.0 - part, part, vec2(o));
      ivec3 q = c;
      q[u] += o.x;
      q[v] += o.y;
      addSide(q, k, near.x * near.y, scene, lamps, open);
    }
    if (scene.w <= 0.01) continue;
    all += vec4((scene.rgb + lamps) / scene.w, 1.0) * facing;
    sky += open / scene.w * facing;
  }
  sky /= max(all.w, 0.01);
  return all.w > 0.0 ? vec4(all.rgb / all.w, min(all.w, 1.0)) : vec4(0.0);
}
