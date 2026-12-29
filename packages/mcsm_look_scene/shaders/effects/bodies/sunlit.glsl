// The light of a look on a scene whose own light is baked into its textures.
// A real sun and the light of the sky by direction take the place of the
// baked maps. The maps stay a measure of how much of the sky a place sees,
// since a shaded place is never brighter than the open shade. All of it is
// linear light with a power of about 2.2 to the display values of these scenes.
#include "bodies/lit_texels.glsl"

uniform Sunlit {
  // xyz the direction towards the sun and w the cells of the blocky shadows
  // per unit of length
  vec4 sun;
  // rgb the sun and w the strength of its highlights
  vec4 colour;
  // rgb the sky above, at the horizon and the light from the ground. In w
  // the strength of the reflected sky, of the relief and of the light through
  // leaves
  vec4 zenith;
  vec4 horizon;
  vec4 ground;
  // x the luminance of the open shade in the baked maps, y the share of
  // their own colour in the shade, z the factor of the scene's lamps and w
  // the share of the sun on characters
  vec4 shade;
  // The rows that take a place to its texel and its depth in the near and in
  // the far map
  vec4 near[3];
  vec4 far[3];
  // The texels across a map, the size of a texel of each and the brightest
  // light that blocks send back into the shade
  vec4 maps;
  // x the metres of leaves that take most of the sunlight that falls through
  // them. The whole part of y is the units of length across the depth of the
  // maps and the fraction the least light of a place in the baked map as a
  // share of the open shade. For
  // characters z is the share of a light that their own shadow takes and w the
  // steps of that shadow
  vec4 leaves;
  // x the share by which the colours of the sun and of the sky tint the light
  // of a character's rig, y the share of the glowing blocks' light on it, z
  // the share of the baked light of lamps that stays and w how much more red
  // than blue that light is, negative for a scene whose baked light is all
  // from lamps
  vec4 skin;
  // x the share of the rig's own light on a character. The rest is the light
  // of the sky and of the lamps around it. y the share of the hue of the
  // horizon in the scene's own mist, z the factor of the colour of the baked
  // light and w the share of its hue in the light of the sky
  vec4 rig;
  // The rows that take a place to its texel and its depth in the map of the
  // characters' shadows
  vec4 key[3];
  // x the share of a lamp's light that such a shadow takes, 0 without a map, and
  // y the part of it that a moon and the rest of the shade lose. z the power of
  // the ambient occlusion. In w the whole part is the pixels of the view to a
  // side of one of its own and the fraction a tenth of the power on characters
  vec4 thrown;
  // x the factor of the light of the sky on characters, whatever their rig
  // gives them. The rest is free
  vec4 person;
}
sunlit;

// Display values to linear light and back, powers of 2.2 and of 1 / 2.2 made
// of square roots. The real powers took half of the shader's time. The way
// there and back is off by one step of 255 at most.
vec3 toLight(vec3 display) {
  display = max(display, vec3(0.0));
  return display * display * (0.8214 * sqrt(sqrt(display)) + 0.1769);
}

vec3 toScreen(vec3 light) {
  vec3 root = sqrt(max(light, vec3(0.0)));
  return 0.955 * root + 0.0955 * sqrt(root) - 0.0511 * max(light, vec3(0.0));
}

// The values that a look's table gives the texture, as whole numbers in the
// members of MaterialParams that the shipped programs leave out
// (mcsm_look's look_sunlit.dart, whose layout a test keeps equal).
struct SunlitValues {
  half1 brightRoughness;
  half1 darkRoughness;
  half1 metalness;
  half1 subsurface;
  half1 emissive;
  half1 from;
  half1 relief;
  bool character;
  // The share of the light of glowing blocks
  half1 lamplight;
  half2 range;
};

SunlitValues sunlitValues() {
  uint a = uint(materialRow(M_FOG_PARAMS).z), b = uint(materialRow(M_FOG_PARAMS).w), c = uint(materialRow(M_DIFFUSE_COLOR).w);
  SunlitValues v;
  v.brightRoughness = half1(float(a & 255u) / 255.0);
  v.darkRoughness = half1(float((a >> 8u) & 255u) / 255.0);
  v.metalness = half1(float((a >> 16u) & 127u) / 127.0);
  v.subsurface = half1(float(b & 127u) / 127.0);
  v.emissive = half1(float((b >> 7u) & 255u) / 255.0 * 8.0);
  v.from = half1(float((b >> 15u) & 31u) / 31.0);
  v.relief = half1(float(c & 31u) / 31.0 * 3.0);
  v.character = (c & 32u) != 0u;
  v.lamplight = half1(float((c >> 6u) & 15u) / 15.0);
  v.range = half2(materialRow(M_AUX).w, materialRow(M_SPEC_COLOR).w);
  return v;
}

// The depth of the near map at the texel [at]. It has a layer for what stands
// still and one for what moves.
float sunlitNear(ivec2 at) {
  return min(texelFetch(sun_near, ivec3(at, 0), 0).x, texelFetch(sun_near, ivec3(at, 1), 0).x);
}

// How far the place [p] off the side [n] is behind the first thing that the
// sun meets, as a share of the depth of the maps and 0 in the sun. It is from
// the near map where that holds the place.
float sunlitBehind(vec3 p, vec3 n) {
  float across = sunlit.maps.x;
  vec4 at = vec4(p + n * max(0.03, 1.5 * sunlit.maps.y), 1.0);
  vec3 place = vec3(dot(at, sunlit.near[0]), dot(at, sunlit.near[1]), dot(at, sunlit.near[2]));
  if (all(greaterThan(place.xy, vec2(2.0))) && all(lessThan(place.xy, vec2(across - 2.0)))) {
    return max(place.z - sunlitNear(ivec2(place.xy)), 0.0);
  }
  at.xyz = p + n * max(0.03, 1.5 * sunlit.maps.z);
  place = vec3(dot(at, sunlit.far[0]), dot(at, sunlit.far[1]), dot(at, sunlit.far[2]));
  if (any(lessThan(place.xy, vec2(2.0))) || any(greaterThan(place.xy, vec2(across - 2.0)))) return 0.0;
  return max(place.z - texelFetch(sun_far, ivec2(place.xy), 0).x, 0.0);
}

float sunlitMap(vec3 p, vec3 n) { return sunlitBehind(p, n) > 0.0002 ? 0.0 : 1.0; }

// Returns the cells of a blocky shadow along a texel of each direction of [g], 0
// where the shadow has none.
vec2 sunlitCells(LitGrid g) {
  float lu = length(g.u), lv = length(g.v);
  if (sunlit.sun.w <= 0.0 || lu <= 0.0 || lv <= 0.0) return vec2(0.0);
  return exp2(round(log2(vec2(lu, lv) * sunlit.sun.w)));
}

// The middle of the shadow's cell at the place [p] for the cells [per].
vec3 sunlitCell(LitGrid g, vec2 per, vec3 p) {
  if (per.x <= 0.0) return p;
  vec2 away = (floor(g.at * per) + 0.5) / per - g.at;
  return p + g.u * away.x + g.v * away.y;
}

// The places of a shadow in a pixel, four for one larger than a cell.
int sunlitPlaces(LitGrid g, vec2 per) {
  vec2 dx = g.dx * per, dy = g.dy * per;
  return max(dot(dx, dx), dot(dy, dy)) > 2.0 ? 4 : 1;
}

#ifdef SUNLIT_GLASS
// The colour of the glass between the sun and the place [p] on a side [n].
vec3 sunlitGlass(vec3 p, vec3 n) {
  vec4 at = vec4(p + n * max(0.03, 1.5 * sunlit.maps.y), 1.0);
  vec3 place = vec3(dot(at, sunlit.near[0]), dot(at, sunlit.near[1]), dot(at, sunlit.near[2]));
  if (any(lessThan(place.xy, vec2(2.0))) || any(greaterThan(place.xy, vec2(sunlit.maps.x - 2.0)))) return vec3(1.0);
  vec4 pane = texelFetch(sun_glass, ivec2(place.xy), 0);
  return pane.w + 0.0002 < place.z ? pane.rgb : vec3(1.0);
}
#endif

const vec2 SUNLIT_INSIDE[4] = vec2[4](vec2(-0.375, -0.125), vec2(0.125, -0.375), vec2(0.375, 0.125), vec2(-0.125, 0.375));

// The share of the sun on the cells of the pixel, whole texels in the sun or
// in the shade.
float sunlitShadow(LitGrid g, vec2 per, vec3 p, vec3 n) {
  if (per.x <= 0.0) return sunlitMap(p, n);
  int count = sunlitPlaces(g, per);
  float open = 0.0;
  for (int i = 0; i < count; i++) {
    vec2 at = g.at;
    if (count > 1) at += SUNLIT_INSIDE[i].x * g.dx + SUNLIT_INSIDE[i].y * g.dy;
    vec2 away = (floor(at * per) + 0.5) / per - g.at;
    open += sunlitMap(p + g.u * away.x + g.v * away.y, n);
  }
  return open / float(count);
}

#ifdef SUNLIT_KEY
// 1 for a place in the shadow of a character or of a thing that moves. The map
// holds nothing else, thus a side needs no way off its own surface. A side that
// is turned away from the light has no shadow of it. A shadow gets weaker with
// the way behind the one who throws it, as the light of a room is not one point.
float sunlitKeyAt(vec3 p) {
  vec4 at = vec4(p, 1.0);
  vec3 place = vec3(dot(at, sunlit.key[0]), dot(at, sunlit.key[1]), dot(at, sunlit.key[2]));
  if (any(lessThan(place.xy, vec2(2.0))) || any(greaterThan(place.xy, vec2(sunlit.maps.x - 2.0)))) return 0.0;
  float behind = (place.z - texelFetch(key_shadow, ivec2(place.xy), 0).x) * sunlit.leaves.y;
  return behind > 0.01 ? 1.0 - 0.8 * smoothstep(5.0, 24.0, behind) : 0.0;
}

// The share of the pixel in that shadow, whole texels as those of the sun.
float sunlitKey(LitGrid g, vec2 per, vec3 p, vec3 n) {
  if (sunlit.thrown.x <= 0.0) return 0.0;
  float turned = smoothstep(0.0, 0.0002, -dot(n, sunlit.key[2].xyz));
  if (turned <= 0.0) return 0.0;
  if (per.x <= 0.0) return turned * sunlitKeyAt(p);
  int count = sunlitPlaces(g, per);
  float dark = 0.0;
  for (int i = 0; i < count; i++) {
    vec2 at = g.at;
    if (count > 1) at += SUNLIT_INSIDE[i].x * g.dx + SUNLIT_INSIDE[i].y * g.dy;
    vec2 away = (floor(at * per) + 0.5) / per - g.at;
    dark += sunlitKeyAt(p + g.u * away.x + g.v * away.y);
  }
  return turned * dark / float(count);
}
#endif

// The light of the sky and of the ground on a side that looks along [n].
vec3 sunlitSky(vec3 n) {
  vec3 above = mix(sunlit.horizon.rgb, sunlit.zenith.rgb, clamp(n.y, 0.0, 1.0));
  return mix(sunlit.ground.rgb, above, smoothstep(-0.8, 0.4, n.y));
}

// The highlight of the sun, GGX with Smith's visibility.
vec3 sunlitHighlight(vec3 f0, float roughness, vec3 n, vec3 v, vec3 l) {
  float nl = dot(n, l);
  if (nl <= 0.0) return vec3(0.0);
  float a = max(roughness * roughness, 0.04), a2 = a * a;
  vec3 h = normalize(v + l);
  float nv = max(dot(n, v), 0.0001 + 0.3 * a);
  float nh = clamp(dot(n, h), 0.0, 1.0), vh = clamp(dot(v, h), 0.0, 1.0);
  float d = (nh * a2 - nh) * nh + 1.0;
  float sum = nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2);
  // A rough side has no bright rim. With all of it grass and stone shine like
  // wet plastic towards a low sun.
  vec3 fresnel = f0 + max(1.0 - roughness - f0, vec3(0.0)) * exp2((-5.55473 * vh - 6.98316) * vh);
  return fresnel * min(a2 / (d * d) * 0.5 / max(sum, 0.00001) * nl, 64.0);
}

// The share of the reflected sky at this angle.
vec3 sunlitReflectance(vec3 f0, float roughness, float nv) {
  vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
  float a = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
  vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
  return f0 * ab.x + ab.y;
}

// The same for a block, which stays stronger than its mirror image at a flat
// angle too.
vec3 sunlitSheen(vec3 f0, float roughness, float nv) {
  return min(sunlitReflectance(f0, roughness, nv), max(f0, vec3(0.2)));
}

// The light of the room that a polished metal or a gem mirrors in the direction
// [to]. The shipped look has a small texture of a room for such a set, whose
// texels cover a side with large and torn patches. This room has the strength of
// that texture, or that of the light at the place where it is stronger, a dark
// floor and a bright line at the height of the eye.
float sunlitRoom(vec3 to, vec3 around, vec3 lamps) {
  const vec3 grey = vec3(0.3, 0.59, 0.11);
  float level = max(1.8 * max(dot(around, grey), dot(lamps, grey)), toLight(vec3(1.15 * materialRow(M_SPEC).z)).x);
  float line = (to.y - 0.12) / 0.16;
  return level * (mix(0.5, 1.0, smoothstep(-0.4, 0.6, to.y)) + 0.8 * exp(-line * line));
}

// The share of that light which the block sends on. A bright metal mirrors
// itself too, which deepens its colour. Gold would else be olive in a dim room.
vec3 sunlitRoomShare(vec3 albedo, float metalness) {
  return albedo * albedo * (1.5 * metalness / max(max(albedo.r, max(albedo.g, albedo.b)), 0.001));
}

// Bends light near the white of the screen towards it. The strongest channel
// alone would clip and turn sunlit wood yellow.
vec3 sunlitShoulder(vec3 light) {
  const float from = 0.55;
  float most = max(light.r, max(light.g, light.b));
  if (most <= from) return light;
  float over = 1.0 - exp((from - most) / (1.0 - from) * 0.6);
  float to = from + (1.0 - from) * over;
  return mix(light * (to / most), vec3(to), 0.05 * over);
}

// The light that a shadow with the open share [soft] leaves a character, with
// the levels of the look and with a least share that keeps a face readable.
// The way from one level to the next is long. A short one makes the texels of a
// character that moves flash.
float sunlitSkin(float soft) {
  float levels = sunlit.leaves.w, at = soft * levels;
  float open = levels > 0.0 ? (floor(at) + smoothstep(0.0, 1.0, fract(at))) / levels : soft;
  return mix(1.0 - sunlit.leaves.z, 1.0, min(open, 1.0));
}

// The parts of a character's texel at the depth [z] of a map that are in the
// light. In y things farther away than a character is large count alone, such
// as a tree. [at] is the place in texels of the map, whose compares blend
// between the texels. [first] has the depths of the four texels around it, those
// of the first row first.
vec2 sunlitClear(vec4 first, vec2 at, float z) {
  vec2 part = fract(at - 0.5);
  vec4 weight = vec4((1.0 - part.x) * (1.0 - part.y), part.x * (1.0 - part.y), (1.0 - part.x) * part.y, part.x * part.y);
  return vec2(dot(step(z - 0.0002, first), weight), dot(step(z - 1.0 / sunlit.leaves.y, first), weight));
}

// The light of the sun on a texel of a character with the middle [p], one value
// for the texel. The shadow of a character on itself keeps the least share of
// [sunlitSkin], that of a tree or of a house is whole.
float sunlitSoft(LitGrid g, vec3 p, vec3 n) {
  float across = sunlit.maps.x;
  vec2 open = vec2(0.0);
  for (int i = 0; i < LIT_PARTS; i++) {
    vec3 q = litTexelAt(g, p, litPart(i));
    vec4 at = vec4(q + n * max(0.03, 1.5 * sunlit.maps.y), 1.0);
    vec3 place = vec3(dot(at, sunlit.near[0]), dot(at, sunlit.near[1]), dot(at, sunlit.near[2]));
    if (all(greaterThan(place.xy, vec2(2.0))) && all(lessThan(place.xy, vec2(across - 2.0)))) {
      ivec2 to = ivec2(floor(place.xy - 0.5));
      open += sunlitClear(vec4(sunlitNear(to), sunlitNear(to + ivec2(1, 0)), sunlitNear(to + ivec2(0, 1)), sunlitNear(to + ivec2(1, 1))),
                          place.xy, place.z);
      continue;
    }
    at.xyz = q + n * max(0.03, 1.5 * sunlit.maps.z);
    place = vec3(dot(at, sunlit.far[0]), dot(at, sunlit.far[1]), dot(at, sunlit.far[2]));
    bool outside = any(lessThan(place.xy, vec2(2.0))) || any(greaterThan(place.xy, vec2(across - 2.0)));
    ivec2 to = ivec2(floor(place.xy - 0.5));
    open += outside ? vec2(1.0)
                    : sunlitClear(vec4(texelFetch(sun_far, to, 0).x, texelFetch(sun_far, to + ivec2(1, 0), 0).x,
                                       texelFetch(sun_far, to + ivec2(0, 1), 0).x, texelFetch(sun_far, to + ivec2(1, 1), 0).x),
                                  place.xy, place.z);
  }
  open /= float(LIT_PARTS);
  return open.y * sunlitSkin(open.x);
}

// The colour [c] with a luminance of 1.
vec3 sunlitHue(vec3 c) { return c / max(dot(c, vec3(0.3, 0.59, 0.11)), 0.0001); }
