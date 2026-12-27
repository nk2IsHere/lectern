#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// The pixel stage of what a look draws over the opaque sets of a scene with
// baked light that it lights anew. KIND 0 is water, clear in the shallows and
// deep blue over far ground, 1 a pane of glass that mirrors the scene and
// colours what is behind it and 2 the reflection of the drawn scene in a set
// that is smooth, which takes the place of the plain sky in that set
// (mesh_sunlit.frag). 3 is the panes of glass behind the nearest one of a
// pixel, which 1 leaves out. The colour is in display values and multiplied by
// the alpha.
// static KIND 0 1 2 3
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;
precision highp float;
precision highp int;
#include "bodies/scene/material_varyings.glsl"
#include "bodies/scene/material_inputs.glsl"

in vec4 v_tt_light;
in vec4 v_tt_view;

#include "bodies/four_lights_params.glsl"
#include "bodies/four_lights_textures.glsl"
#include "bodies/lit_types.glsl"
#include "bodies/sunlit_textures.glsl"
uniform texture2DArray sun_near;
uniform texture2D sun_far;

#include "bodies/four_lights.glsl"
#include "bodies/sunlit.glsl"
// A stage that declares a block and does not read it crashes on NVIDIA.
#if KIND != 2
#include "bodies/sunlit_lamps.glsl"
#endif
#include "bodies/sunlit_over.glsl"
#if KIND == 1 || KIND == 3
// The depth of the nearest pane with its slope, from shadow/caster.frag
uniform texture2D over_panes;
#endif
#define CAUSTIC_WEB vec4(1.0, seen.web.x / 16.0, seen.planes.w / 4.0, 0.0)
#include "bodies/look_caustics.glsl"
#include "bodies/water_waves.glsl"

const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

// The mean colour of the game's still water over the brightness of its darkest
// texel. Most frames of that texture have no smaller mips with a mean.
const vec3 WATER_MEAN = vec3(0.129, 0.186, 0.672) / 0.235;

vec2 surfaceUv() {
  highp vec2 uv0 = GetUV0();
  vec4 ur = materialRow(M_UV_ROT);
  return vec2(uv0.x * ur.x + uv0.y * ur.z, uv0.x * ur.y + uv0.y * ur.w) * materialRow(M_UV_XFORM).xy +
         materialRow(M_UV_XFORM).zw;
}

// The light of the scene around the place without the sun, and in w how much of
// the sky it sees, by the baked light as in mesh_sunlit.
vec4 aroundHere(vec3 side, vec3 lit) {
  vec3 sky = sunlitSky(side);
  if (materialRow(M_MODE).x < 0.5) {
    // Without a map the scene's light for the set tells how bright it is.
    float open = clamp(dot(lit, LUMINANCE) / max(sunlit.shade.x, 0.001), 0.0, 1.0);
    return vec4(mix(lit, sky, 0.5 + 0.5 * open), open);
  }
  vec4 lm = lightTexel(materialRow(M_MISC).x > 0.5 ? GetUV1() : GetUV0());
  vec3 light = lm.rgb * materialRow(M_LM).x * lm.a, baked = toLight(light * light);
  float open = clamp(dot(baked, LUMINANCE) / max(sunlit.shade.x, 0.001), 0.0, 1.0);
  return vec4(mix(baked, sky, open), open);
}

// The scene's own mist at the place, its colour and in w its share.
vec4 mistHere(float depth) {
  vec3 mist = materialRow(M_FOG_COLOR).rgb;
  mist = mix(mist, dot(mist, LUMINANCE) * sunlitHue(toScreen(sunlit.horizon.rgb)), sunlit.rig.y);
  return vec4(mist, clamp((depth - materialRow(M_FOG_PARAMS).x) * materialRow(M_FOG_PARAMS).y, 0.0, 1.0) *
                        materialRow(M_FOG_COLOR).a * materialRow(M_MISC).z);
}

// 1 for a side at a flat angle to the view. The rays of two of its texels meet
// far away from each other, which would draw the texels as a pattern.
float skimsAt(vec3 side, vec3 toEye) { return 1.0 - smoothstep(0.25, 0.65, dot(side, toEye)); }

// Writes the light [own] with the share [passes] of [behind]. The frame holds
// the scene with the blended sets behind this one, thus the blend keeps the
// mean share of it and the rest comes from the copy of the opaque scene.
void writeOver(vec3 own, vec3 behind, vec3 passes, vec2 at, float depth, float litA, float edge) {
  float mean = clamp(dot(passes, LUMINANCE), 0.0, 0.95), alpha = 1.0 - mean;
  vec4 mist = mistHere(depth);
  vec3 display = toScreen(own / max(alpha, 0.05));
  display = mix(display, mist.rgb, mist.w);
  display = max(TtColorCorrect(display, litA) * materialRow(M_MISC).y, vec3(0.0));
  vec3 whole = toScreen(toLight(min(display, vec3(3.0))) * alpha + behind * passes);
  vec3 here = max(textureLod(sampler2D(over_behind, over_behind_S), at, 0.0).rgb, vec3(0.0));
  frag_color = vec4(whole - here * mean, alpha) * edge;
}

#if KIND != 2
// The light that a set has in the original game, in display values, with [own]
// from the lights for its object.
vec3 shippedLight(vec3 own) {
  if (materialRow(M_MODE).x < 0.5) return own;
  vec4 lm = lightTexel(materialRow(M_MISC).x > 0.5 ? GetUV1() : GetUV0());
  vec3 map = lm.rgb * materialRow(M_LM).x * lm.a;
  return own + map * map;
}
#endif

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  vec2 uv = surfaceUv();
  vec4 vc = materialRow(M_MODE).w > 0.5 ? GetVertexColor() : vec4(1.0);
  vec3 p = TtFrame(GetWorldPosition()), eye = seen.eye.xyz - p;
  float away = length(eye);
  vec3 toEye = eye / away;
  float depth = dot(-eye, seen.ahead.xyz), stretch = away / max(depth, 0.0001);
  vec3 side = normalize(TtFrame(GetWorldNormal()));
  vec2 at = gl_FragCoord.xy / vec2(seen.right.w, seen.up.w);
  vec4 lit4 = max(v_tt_light, vec4(0.0));
  if (materialRow(M_MODE).y > 0.5) lit4 = max(TtLit(p, side, vc.rgb), vec4(0.0));
  vec3 lit = toLight(lit4.rgb), l = sunlit.sun.xyz, sun = sunlit.colour.rgb;
  vec4 d = diffuseTexel(uv);

#if KIND == 0
  if (dot(side, toEye) < 0.0) side = -side;
  OverWater v = overWater();
  // The blocks of a pond can lean a little. Those of a stream or of a fountain
  // fall where they do.
  float time = seen.eye.w, flatness = step(v.streams ? 0.999 : 0.95, abs(side.y));
  bool below = side.y < -0.7;
  // The lean of a pond shows in its outline alone. Each block would else mirror
  // the scene in its own direction, which draws the seams of the blocks.
  if (flatness > 0.5) side = vec3(0.0, sign(side.y), 0.0);
  vec3 toX = dFdx(p), toY = dFdy(p);
  float pixel = max(length(toX), length(toY)), texels = sqrt(length(toX) * length(toY));
  vec2 own2 = ripples(p.xz * v.scale, time, pixel * v.scale) * 0.2;
  vec3 tilt = -vec3(own2.x, 0.0, own2.y) * flatness * v.waves;
  vec3 normal = normalize(side + tilt);
  vec2 spark = glitter(p.xz, time, texels) * flatness;
  vec3 texelNormal = normalize(side + tilt * 0.3 + vec3(spark.x, 0.0, spark.y));

  // The mirror steps with the texels while one is larger than a pixel.
  vec3 from = p;
  vec3 flatter = normalize(side + tilt * 0.15);
  if (flatness > 0.5) {
    vec2 middle = (floor(p.xz * 16.0) + 0.5) / 16.0;
    float steps = 1.0 - smoothstep(0.5, 1.0, pixel * 16.0);
    from.xz = mix(p.xz, middle, steps);
    vec2 texelWave = ripples(from.xz * v.scale, time, pixel * v.scale) * 0.2;
    flatter = normalize(side - vec3(texelWave.x, 0.0, texelWave.y) * (0.15 * v.waves));
  }
  float faces = dot(flatter, toEye);
  if (faces < 0.05) flatter = normalize(flatter + toEye * (0.05 - faces));

  vec4 around = aroundHere(side, lit);
  vec3 cell = flatness > 0.5 ? vec3(from.x, p.y, from.z) : p;
  float open = dot(l, side) > 0.0 ? sunlitMap(cell, side) : 0.0;
  LampSum blocks = sunlitLamps(dot(-v_viewvector, view_info.camera_forward.xyz), cell, cell, vec3(0.0), vec3(0.0), side, half3(side), half3(texelNormal), toEye, half3(0.02), v.roughness, false);
  vec3 light = around.rgb + sun * (open * clamp(dot(l, side), 0.0, 1.0)) + blocks.light;
  light = sunlitShoulder(light);
  // 1 for a dark scene, by its sky. The light at the place does not count. The
  // water on both sides of a shadow or of a lamp's light is of one kind.
  float dim = 1.0 - smoothstep(0.03, 0.15, max(dot(sunlit.zenith.rgb, LUMINANCE), dot(sunlit.horizon.rgb, LUMINANCE)));

  // A set may tint its water, such as that of a swamp.
  vec3 hue = seen.water.rgb * materialRow(M_DIFFUSE_COLOR).rgb;
  // Dark water hides its ground sooner. The steps of the ground would else be
  // the one thing to see in it.
  float depthOf = max(v.depth * seen.planes.z * mix(1.0, 0.2, dim), 0.01);
  // Falling water shows its texture, which tells it from a pane of glass.
  // Its streaks differ little from the blue around them.
  float drawn = v.streams ? 1.0 : max(v.texel, 1.0 - flatness);
  float darkest = materialRow(M_AUX).w;
  vec3 plain = v.streams || darkest <= 0.0 ? diffuseLevel(uv, 8.0).rgb : WATER_MEAN * darkest;
  float texel = smoothstep(0.95, 1.25, dot(d.rgb, vec3(1.0)) / max(dot(plain, vec3(1.0)), 0.01));
  // The way of the light through the water to the ground.
  float ground = groundAt(at), thick = max(ground - depth, 0.0) * stretch;
  vec3 bend = normal - side;
  vec2 across = vec2(dot(bend, normalize(seen.right.xyz)), -dot(bend, normalize(seen.up.xyz)));
  vec2 bent = clamp(at + across * (v.refraction * min(thick, 2.0) / max(away, 1.0)), vec2(0.0), vec2(1.0));
  float bentGround = groundAt(bent);
  if (bentGround < depth) {
    bent = at;
    bentGround = ground;
  }
  float through = max(bentGround - depth, 0.0) * stretch;
  if (flatness < 0.5) through = min(through, 0.5);
  if (below) through = min(through, 0.5 * depthOf);
  // Water takes the red first, which makes the shallows turquoise. What it
  // scatters back turns to a deep blue with the ground far below.
  vec3 shows = exp(-(through + 0.6) / depthOf * vec3(3.6, 0.95, 0.6) / max(hue, vec3(0.05)));
  float hidden = 1.0 - dot(shows, LUMINANCE);
  vec3 tint = mix(vec3(0.05, 0.42, 0.48), vec3(0.025, 0.13, 0.38), smoothstep(0.2, 0.95, hidden)) * hue;
  vec3 body = mix(tint, vec3(0.75, 0.9, 1.0), texel * drawn * 0.7);

  // The strongest suns of these scenes would wash the water out.
  vec3 glare = sun * min(1.0, 2.0 / max(dot(sun, LUMINANCE), 0.01));
  // The water has its own colour in a yellow light too.
  light = body * mix(vec3(dot(light, LUMINANCE)), light, 0.4);
  // In a dark scene, such as one under the moon, water keeps the light that the
  // scene has for it, in a deep blue of its own.
  // The texels of its texture are not those of the look's waves, thus still water
  // leaves them out.
  vec3 own = shippedLight(lit4.rgb) * mix(d.rgb, plain, flatness) * materialRow(M_DIFFUSE_COLOR).rgb;
  vec3 night = toLight(min(own, vec3(1.0)));
  night = mix(night, vec3(0.04, 0.2, 1.0) * hue * dot(night, LUMINANCE) * 5.0, 0.6);
  // A fall is full of air, which its texture shows.
  float film = mix(0.3 + 0.4 * texel, 0.25 * texel, flatness) * drawn;
  film = max(film, 0.8 * dim * (1.0 - flatness));
  vec3 scattered = light * (mix(0.65, v.deep * seen.web.y, hidden) * (1.0 - shows) + film);
  // Without a sun nothing glitters. The waves shade the water then, and single
  // texels on their crests lean to the eye and show the sky.
  float crest = dot(normal.xz, vec2(0.6, 0.8)) * 14.0;
  float turned = dot(spark, normalize(toEye.xz + 1e-4));
  float moves = 1.0 + 0.45 * crest / (0.5 + abs(crest)) + 0.6 * turned + 5.0 * smoothstep(0.2, 0.23, turned) * smoothstep(0.35, 0.7, crest);
  scattered += night * (1.6 * dim * max(hidden, film) * mix(1.0, moves, flatness));

  float mirror = below ? 0.0 : sunlitReflectance(vec3(0.02), v.roughness, clamp(dot(flatter, toEye), 0.0, 1.0)).x;
  vec3 to = reflect(-toEye, flatter);
  to.y = flatness > 0.5 && !below ? abs(to.y) : to.y;
  vec4 mirrored = mirror > 0.01 ? mirrorOver(from + side * 0.02, to, below ? -side : side, 0.02, 1.0) : vec4(0.0);
  vec3 reflected = mix(sunlitSky(to) * max(around.w, 0.25), mirrored.rgb, mirrored.w);
  vec3 flash = sunlitHighlight(vec3(0.02), max(v.roughness, 0.05), texelNormal, toEye, l) * glare * (open * v.glitter * mix(0.28, 1.0, dim));
  // The smooth side of a fall would show a lamp as a round spot.
  flash = min(flash * flatness + blocks.specular * (v.glitter * flatness), vec3(3.0));

  vec3 behind = behindAt(bent, 0.0);
  float web = seen.water.w;
  if (web > 0.0 && flatness > 0.5 && !below && !v.streams) {
    // The place of the ground that the bent ray shows, by the middle of its
    // texel.
    vec2 ndc = (bent - 0.5) * vec2(2.0, -2.0);
    vec3 bed = seen.eye.xyz + (seen.ahead.xyz + seen.right.xyz * ndc.x + seen.up.xyz * ndc.y) * bentGround;
    vec3 up = normalize(cross(dFdx(bed), dFdy(bed)) + vec3(0.0, 1e-9, 0.0));
    up *= dot(up, toEye) < 0.0 ? -1.0 : 1.0;
    vec3 texelAt = mix((floor(bed * 16.0) + 0.5) / 16.0, bed, step(0.7, abs(up)));
    float shines = sunlitMap(texelAt, up) * mix(0.15, 1.0, step(0.7, up.y)) * step(0.05, dot(up, l));
    // The waves bundle the light of the sun alone. A ground beside a lamp has
    // less of it.
    float sunny = dot(sun, LUMINANCE) * max(dot(up, l), 0.0);
    shines *= sunny / max(sunny + dot(around.rgb + blocks.light, LUMINANCE), 0.0001);
    shines *= web * smoothstep(0.0, 0.2, through) * exp(-through / (1.5 * depthOf));
    vec2 comes = texelAt.xz + l.xz / max(l.y, 0.2) * (p.y - texelAt.y);
    float line = causticsAt(comes, time, pixel * bentGround * stretch / away);
    behind *= max(1.0 + shines * (1.1 * line - 0.3), 0.0);
    behind += glare * (0.08 * shines * line);
  }
  vec3 passes = shows * (1.0 - film) * (1.0 - mirror);
  float edge = materialRow(M_MISC).w > 0.5 ? clamp(vc.a * materialRow(M_LM).z, 0.0, 1.0) : 1.0;
  writeOver(scattered * (1.0 - mirror) + reflected * mirror + flash, behind, passes, at, depth, lit4.a, edge);

#elif KIND == 1 || KIND == 3
  bool front = dot(side, toEye) > 0.0;
  if (!front) side = -side;
  float a = materialRow(M_MISC).w > 0.5 ? d.a * vc.a * materialRow(M_LM).z : 1.0;
  if (materialRow(M_MODE).z > 0.5 && a <= materialRow(M_LM).y) discard;
  float f0 = materialRow(M_AUX).w;
  LitGrid g = litGridAt(uv, diffuseSize(), -TtFrame(v_viewvector));
  bool hidden = gl_FragCoord.z > texelFetch(over_panes, ivec2(gl_FragCoord.xy), 0).x + 0.000001;
  if (hidden != (KIND == 3)) discard;
  vec2 per = sunlitCells(g);
  vec3 cell = mix(sunlitCell(g, per, p), p, smoothstep(0.7, 1.4, g.footprint));
  // The lean of the pane. Each block has its own and a soft wave in it.
  vec3 block = floor(p - side * 0.05);
  vec2 cellAt = vec2(block.x + block.z * 57.0, block.y);
  vec3 lean = vec3(litNoise(cellAt), litNoise(cellAt + 17.0), litNoise(cellAt + 31.0)) - 0.5;
  lean = lean * 0.05 + 0.012 * sin(p.yzx * vec3(5.1, 4.3, 4.7) + 6.2831 * lean);
  vec3 normal = normalize(side + lean - side * dot(lean, side));

  vec3 albedo = toLight(d.rgb * materialRow(M_DIFFUSE_COLOR).rgb);
  vec4 around = aroundHere(side, lit);
  float open = dot(l, side) > 0.0 ? sunlitShadow(g, per, p, side) : 0.0;
  LampSum blocks = sunlitLamps(dot(-v_viewvector, view_info.camera_forward.xyz), cell, cell, vec3(0.0), vec3(0.0), side, half3(side), half3(normal), toEye, half3(f0), 0.1, false);
  // The clear texels let the light of the sun and of a lamp through. All of it on
  // them would make a pane beside a lamp a bright sheet.
  bool gem = materialRow(M_SPEC_COLOR).w < 0.0;
  float solid = gem ? 1.0 : mix(0.12, 1.0, smoothstep(0.4, 0.9, a));
  vec3 light = around.rgb + (sun * (open * clamp(dot(l, side), 0.0, 1.0)) + blocks.light) * solid;
  float mirror = front ? sunlitReflectance(vec3(f0), 0.08, clamp(dot(normal, toEye), 0.0, 1.0)).x : 0.0;
  // A side mirrors in one flat direction with one ray for each texel, as a
  // smooth set does.
  vec2 middle = (floor(g.at) + 0.5 - g.at) * (1.0 - max(smoothstep(0.5, 1.0, g.footprint), skimsAt(side, toEye)));
  vec3 from = p + g.u * middle.x + g.v * middle.y;
  vec3 to = reflect(normalize(from - seen.eye.xyz), side);
#if KIND == 3
  vec4 mirrored = vec4(0.0);
#else
  vec4 mirrored = mirror > 0.01 ? mirrorOver(from + side * 0.02, to, side, 0.01, 0.75) : vec4(0.0);
#endif
  vec3 reflected = mix(sunlitSky(to) * around.w, mirrored.rgb, mirrored.w);
  vec3 flash = min(sunlitHighlight(vec3(f0), 0.12, normal, toEye, l) * sun * open + blocks.specular, vec3(2.0));
  // The light that the pane has of its own in the shipped look, from the
  // scene's lights for it, its glow and its environment. It stays where it is
  // stronger than that of the look, as glass can glow or stand for a window of
  // a bright day.
  vec3 paint = d.rgb * materialRow(M_DIFFUSE_COLOR).rgb, shipped = shippedLight(lit4.rgb) * paint;
  shipped += emissiveTexel(GetUV0()).rgb * paint * materialRow(M_LM).w;
  if (materialRow(M_AUX).x > 0.5 && !gem) {
    vec3 r = reflect(-toEye, side);
    shipped += auxTexel(r.xy * vec2(0.5, -0.5) + 0.5).rgb * auxTexel(uv).a * materialRow(M_SPEC).z;
  }
  vec3 shades = max(sunlitShoulder(albedo * light), toLight(min(shipped, vec3(1.5))));
  // The front of a gem shines like its solid sides (mesh_sunlit.frag).
  if (gem) shades += sunlitRoomShare(albedo, 0.4) * sunlitRoom(to, around.rgb * step(0.5, materialRow(M_MODE).x), lit);
  // The pane takes the light from what is behind by its own colour.
  vec3 hue = d.rgb / max(max(d.r, max(d.g, d.b)), 0.001);
  vec3 passes = (1.0 - a) * (1.0 - mirror) * mix(vec3(1.0), hue, 0.35 * smoothstep(0.02, 0.3, a));
  // The pane does not shift what is behind it. The copy of the scene has no
  // panes and no water, thus a shifted one is wrong behind a second pane.
  writeOver(shades * a * (1.0 - mirror) + reflected * mirror + flash, behindAt(at, 0.0), passes, at, depth, lit4.a, 1.0);

#else
  float a = d.a * vc.a * materialRow(M_LM).z;
  if (materialRow(M_MODE).z > 0.5 && a <= materialRow(M_LM).y) discard;
  SunlitValues v = sunlitValues();
  vec3 albedo = toLight(d.rgb * materialRow(M_DIFFUSE_COLOR).rgb);
  LitGrid g = litGridAt(uv, diffuseSize(), -TtFrame(v_viewvector));
  // The texel's roughness and its lean are those of mesh_sunlit.
  vec2 cell = floor(g.at) + 0.5;
  float here = litHeight(toLight(diffuseLevel(cell * g.texel, 0.0).rgb));
  float bright = v.range.y > 0.0 ? litBright(v.range, here, 0.0) : 0.5;
  bright = mix(bright, 0.5, smoothstep(0.7, 1.4, g.footprint));
  float roughness = clamp(mix(v.darkRoughness, v.brightRoughness, bright), 0.05, 1.0);
  float polish = mix(1.0 - smoothstep(0.3, 0.8, roughness), 1.0, v.metalness);
  vec3 f0 = mix(vec3(0.04), albedo, v.metalness);
  vec3 share = sunlitSheen(f0, roughness, clamp(dot(side, toEye), 0.0, 1.0)) * (polish * sunlit.zenith.w);
  // A rough or a weak reflection shows no more than the colour of the sky. Stone
  // is never smooth enough for more, other than metal, glass and gems. A row of
  // windows at a flat angle would show torn pieces of the scene between their
  // frames.
  float metal = step(0.3, float(v.metalness)), faces = dot(side, toEye);
  vec2 until = mix(vec2(0.3, 0.4), vec2(0.55, 0.75), metal);
  // A metal with a room of its own mirrors that in the first draw.
  bool room = materialRow(M_AUX).x > 0.5 && v.metalness > 0.0;
  if (room) share = sunlitRoomShare(albedo, v.metalness);
  float drawn = (1.0 - smoothstep(until.x, until.y, roughness)) * max(metal, smoothstep(0.1, 0.35, faces)) * smoothstep(0.02, 0.06, max(share.r, max(share.g, share.b)));
  if (drawn <= 0.0 || faces <= 0.0) discard;
  // One ray for each texel, from its middle, as far as the texel is larger
  // than a pixel.
  float skims = skimsAt(side, toEye);
  vec3 from = mix(p + g.u * (cell.x - g.at.x) + g.v * (cell.y - g.at.y), p, max(smoothstep(0.5, 1.0, g.footprint), skims));
  vec3 look = normalize(from - seen.eye.xyz), to = reflect(look, side);
  vec4 mirrored = mirrorOver(from + side * (0.01 + 0.002 * away), to, side, roughness * roughness * 0.6, 1.0);
  if (mirrored.w * drawn < 0.01) discard;
  vec4 around = aroundHere(side, lit);
  // The light that the first draw shows in the place of the scene.
  vec3 plain = sunlitSky(to) * around.w;
  plain = mix(plain, vec3(1.8 * dot(max(plain, around.rgb), LUMINANCE)), 0.8 * v.metalness);
  if (room) {
    float mapped = step(0.5, materialRow(M_MODE).x);
    plain = vec3(sunlitRoom(to, around.rgb * mapped, lit * mix(1.0, sunlit.shade.z, mapped)));
    // A dark hall takes no more than half of the shine, as gold would be brown.
    mirrored.rgb = max(mirrored.rgb, 0.5 * plain);
  }
  vec3 was = max(textureLod(sampler2D(over_behind, over_behind_S), at, 0.0).rgb, vec3(0.0));
  // The scene's own mist lies before the reflection too.
  float clear = 1.0 - mistHere(depth).w;
  vec3 before = toLight(was), light = before + share * (mirrored.rgb - plain) * (mirrored.w * drawn * clear);
  // The first draw has the bevels and the corners in that light too. A part of
  // what is there stays, as a channel below zero would show as a false colour.
  light = max(light, 0.3 * before);
  frag_color = vec4(toScreen(max(light, vec3(0.0))), 1.0);
#endif
  // The branch never runs. It keeps every input in the stage's interface.
  if (gl_FragCoord.x < -1.0) frag_color.r += v_tt_view.x + auxTexel(vec2(0.0)).x + emissiveTexel(vec2(0.0)).x + lightTexel(vec2(0.0)).x + view_info.camera_forward.x;
}
