#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// The pixel stage of an opaque mesh in a scene with baked light, which a
// build-time mod's look chooses in the place of mesh_four_lights. A sun with
// real shadows and the sky light it (bodies/sunlit.glsl), with the values
// that the look's table gives the base texture. Its colour is in display
// values, as the scene buffer of these scenes holds them.
// static BOUNCE
// static FORM 0 1 2 3
// BOUNCE takes the light of the surroundings from the look
// (bodies/look_sides.glsl) in the place of the baked colours. FORM is 1 for a
// block, 2 for a plant and 3 for a character, none of which glows or has a
// second texture or a shine of its own. 0 draws every set.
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
uniform texture2D tt_occlusion;
uniform sampler s4;
#define tt_occlusion_S s4
uniform texture2DArray sun_near;
uniform texture2D sun_far;
uniform texture2D sun_glass;
uniform texture2D key_shadow;
uniform texture2D view_occlusion;
#define SUNLIT_GLASS
#define SUNLIT_KEY

#include "bodies/four_lights.glsl"
#include "bodies/light_map.glsl"
#include "bodies/sunlit.glsl"
#include "bodies/sunlit_lamps.glsl"

#if BOUNCE
#include "Gi/bodies/probe_block.glsl"
uniform textureBuffer giProbes;
uniform texture2D giIrradiance;
uniform texture2D giDistance;
uniform sampler s13;
#define giIrradiance_S s13
#define giDistance_S s13
#define GI_SAMPLER s13
#include "Gi/bodies/gi_probes.glsl"
uniform utexture3D giCells;
uniform texture2D giSides;
#define LIGHTMAP 0
#include "bodies/look_sides.glsl"
#endif
#include "bodies/view_open.glsl"
#include "bodies/clear_way.glsl"

const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

// The open share of the light under the characters' own shadows, which
// shadow/occlusion.frag has put into this pixel for its texel.
float ownShadow() {
  if (materialRow(M_SHADOW).y < 0.5 || materialRow(M_SHADOW).x < 0.5) return 1.0;
  float dark = texelFetch(tt_occlusion, ivec2(gl_FragCoord.xy), 0).a;
  return clamp(1.0 - dark / max(materialRow(M_SHADOW).z, 0.001), 0.0, 1.0);
}

#if BOUNCE
// The light of the surroundings on a side at [p] and in w how sure it is. The
// shade in the open takes the hue of the sky.
vec4 aroundOf(vec3 p, vec3 side, vec3 toEye, bool cells) {
  float open = 0.0;
  half4 near = half4(cells ? sideLight(p, side, open) : vec4(0.0));
  if (near.w < 0.999) {
    vec4 probe = probeIrradiance(p, side, toEye);
    near.rgb = half3(mix(probe.rgb / PI, near.rgb, near.w));
    open = mix(probe.a, open, near.w);
  }
  vec3 light = near.rgb * cb4.probeLamps.y;
  light = mix(light, dot(light, LUMINANCE) * BOUNCE_SKY.rgb, BOUNCE_SKY.w * smoothstep(0.02, 0.2, open));
  return vec4(light, near.w);
}
#endif

// 0 for a place that the artists left dark and 1 for a lit one, against the
// brightness of the scene's own open shade.
float notDark(float light) { return smoothstep(0.007, 0.15, light / max(sunlit.shade.x, 0.001)); }

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  SunlitValues v = sunlitValues();
#if FORM
  v.character = FORM == 3;
  v.emissive = half1(0.0);
#endif
  highp vec2 uv0 = GetUV0();
  vec4 ur = materialRow(M_UV_ROT);
  highp vec2 uv = vec2(uv0.x * ur.x + uv0.y * ur.z, uv0.x * ur.y + uv0.y * ur.w) *
                materialRow(M_UV_XFORM).xy + materialRow(M_UV_XFORM).zw;
  vec4 d, middleTexel;
  vec2 texels;
  diffuseTexels(uv, litUpper(uv), d, texels, middleTexel);
  if (FORM == 0 && materialRow(M_DETAIL_MOVE).w > 0.5) {
    vec2 du = GetUV1();
    vec4 dx = materialRow(M_DETAIL_XFORM);
    vec4 dt = auxTexel(vec2(du.x * dx.x + du.y * dx.z, du.x * dx.y + du.y * dx.w) + materialRow(M_DETAIL_MOVE).xy);
    d.rgb = mix(d.rgb, dt.rgb, dt.a * materialRow(M_DETAIL_MOVE).z);
  }
  half4 vc = half4(materialRow(M_MODE).w > 0.5 ? GetVertexColor() : vec4(1.0));
  float a = d.a * vc.a * materialRow(M_LM).z;
  if (materialRow(M_MODE).z > 0.5 && a <= materialRow(M_LM).y) discard;
  if (materialRow(M_MODE).z > 1.5 && clearsWay(v_viewvector, view_info.camera_forward.xyz, view_info.clear_way, view_info.clear_near, 0.0)) discard;

  vec3 p = TtFrame(GetWorldPosition());
  vec3 side = normalize(TtFrame(GetWorldNormal()));
  vec3 toEye = normalize(TtFrame(v_viewvector));
  half3 albedo = half3(toLight(d.rgb * materialRow(M_DIFFUSE_COLOR).rgb));
  LitGrid g = litGridAt(uv, texels, -TtFrame(v_viewvector));
  vec2 per = sunlitCells(g), toMiddle = litToMiddle(g), centre = litWay(g, toMiddle);

  vec3 l = sunlit.sun.xyz;
  // Wool and snow let a little light through too, but are no plants.
  bool leaf = FORM == 0 ? v.subsurface > 0.3 : FORM == 2;
  bool mapped = FORM != 3 && materialRow(M_MODE).x > 0.5, outdoors = mapped || leaf && !v.character;
  float share = outdoors ? 1.0 : sunlit.shade.w;
  // A character has one shade per texel, thus its light is that of the
  // texel's middle.
  vec2 middle = v.character ? centre : vec2(0.0);
  if (v.character) {
    p = litTexelAt(g, p, toMiddle);
    side = normalize(side + dFdx(side) * middle.x + dFdy(side) * middle.y);
  }

  // What the place alone decides comes first. These reads need many registers at
  // once, of which the values of the material would hold a part.
  float depth = dot(-v_viewvector, view_info.camera_forward.xyz);
  half3 toCell = half3(v.character ? vec3(0.0) : sunlitCell(g, per, p) - p);
  vec3 place = p + toCell * (1.0 - smoothstep(0.7, 1.4, g.footprint));
  half1 seen = half1(1.0);
  if (sunlit.thrown.z > 0.0) {
    bool hidden;
    seen = half1(viewOpen(g, depth, floor(sunlit.thrown.w), hidden));
#if BOUNCE
    if (!leaf && !v.character) seen = half1(min(seen, blockOpen(place, p, side, hidden, g, depth, floor(sunlit.thrown.w))));
#endif
  }
#if BOUNCE
  half1 has = half1(outdoors || v.character ? bounceAt(p) : 0.0);
  half3 bounced = half3(0.0);
  if (has > 0.0) bounced = half3(aroundOf(p, side, toEye, outdoors).rgb);
#endif
  half3 map = half3(0.0), mapHue = half3(0.0);
  if (outdoors && mapped) {
    // One light per texel, that of its middle, as a shadow in the map would
    // else have a soft edge.
    vec2 at = materialRow(M_MISC).x > 0.5 ? GetUV1() : GetUV0();
    vec2 way = g.footprint < 0.7 ? centre : vec2(0.0);
    half3 places[9];
    at += dFdx(at) * way.x + dFdy(at) * way.y;
    if (lightMapIsColor()) {
      half3 all = half3(lightMapTexel().rgb);
      for (int i = 0; i < 9; i++) places[i] = all;
    } else {
      lightAround(at, places);
    }
    map = half3(litHardLight(places, mapHue) * materialRow(M_LM).x);
  }
  half1 shadow = half1(0.0);
  if (v.character) {
    if (share > 0.0 && dot(l, side) > 0.0) shadow = half1(sunlitSoft(g, p, side));
  } else if (share > 0.0 && dot(l, side) > 0.0) {
    shadow = half1(sunlitShadow(g, per, p, side));
  }
  // The shadow of a character takes a share of the light that the maps hold.
  half1 thrown = half1(v.character ? 0.0 : sunlitKey(g, per, p, side) * sunlit.thrown.x);

  // The texel's height, its roughness and its bevel, as in mesh_lit.
  vec2 cell = floor(g.at) + 0.5;
  float here = litHeight(toLight(middleTexel.rgb));
  float bright = v.range.y > 0.0 ? litBright(v.range, here, 0.0) : 0.5;
  bright = mix(bright, 0.5, smoothstep(0.7, 1.4, g.footprint));
  float roughness = clamp(mix(v.darkRoughness, v.brightRoughness, bright), 0.05, 1.0);
  half3 normal = half3(side), soft = normal;
  float relief = v.relief * sunlit.horizon.w * (1.0 - smoothstep(0.2, 0.45, g.footprint));
  if (relief > 0.0 && !v.character) {
    // A pixel is on the bevels towards the nearer neighbour of each direction.
    vec2 inside = fract(g.at), to = mix(vec2(-1.0), vec2(1.0), step(0.5, inside));
    bvec2 bevel = greaterThan(abs(inside - 0.5), vec2(0.25));
    vec4 besides, aboves;
    diffusePair((cell + vec2(to.x, 0.0)) * g.texel, (cell + vec2(0.0, to.y)) * g.texel, besides, aboves);
    float beside = bevel.x ? litHeight(toLight(besides.rgb)) : here;
    float above = bevel.y ? litHeight(toLight(aboves.rgb)) : here;
    vec2 slopes = 2.0 * to * vec2(litStep(here, beside), litStep(here, above));
    vec3 tilt = slopes.x * g.u / max(length(g.u), 1e-9) + slopes.y * g.v / max(length(g.v), 1e-9);
    normal = half3(normalize(side - relief * tilt));
    soft = half3(normalize(side - 0.33 * relief * tilt));
  }

  half1 facing = half1(clamp(dot(l, soft), 0.0, 1.0) * (v.character ? 1.0 : smoothstep(0.0, 0.05, dot(l, side))));

  half3 f0 = half3(mix(vec3(0.04), albedo, v.metalness));
  // The glowing blocks, on the middle of the texel where a pixel is smaller.
  half3 wideX = half3(v.character ? g.u : g.footprint > 1.0 ? dFdx(p) : vec3(0.0));
  half3 wideY = half3(v.character ? g.v : g.footprint > 1.0 ? dFdy(p) : vec3(0.0));
  vec2 wide = v.character ? vec2(0.0) : litWideWay(g.at, litWideCells(sunlit.sun.w, g.u, g.v), g.dx, g.dy);
  vec3 lampPlace = wide == vec2(0.0) ? place : p + g.u * wide.x + g.v * wide.y;
  LampSum blocks = sunlitLamps(depth, place, lampPlace, wideX, wideY, side, soft, normal, toEye, f0, roughness, v.character);
  // The light of the scene's own lamps, which has no sun in it.
  half4 lit4 = half4(v_tt_light + dFdx(v_tt_light) * middle.x + dFdy(v_tt_light) * middle.y);
  if ((FORM == 0 || FORM == 3) && materialRow(M_MODE).y > 0.5) lit4 = half4(TtLit(p, side, vc.rgb));
  // Some lights of a scene are below zero and take light from the baked map.
  half3 taker = min(lit4.rgb, half3(0.0));
  lit4 = max(lit4, half4(0.0));
  half3 lamps = half3(toLight(lit4.rgb));
  half3 around = half3(0.0);
  float open = 0.0;
  // A baked place that is far more red than blue has the light of a lamp,
  // unless the sun is on it. The glowing blocks take the place of most of that
  // light around them. The rest is what the room sends back into their shadows.
  half1 lampLit = half1(0.0), kept = half1(1.0), reached = half1(1.0);
  if (outdoors) {
    // Grass without a map has its place's brightness in its own light.
    half3 baked = lamps, warmth = lamps;
    lamps = half3(mapped ? lamps * sunlit.shade.z : vec3(0.0));
    if (mapped) {
      baked = half3(toLight(max(map * map + taker, vec3(0.0))));
      warmth = mapHue;
    }
    // A shadow in the map of something that is gone in the story has a least
    // light in the colour of the room.
    vec3 room = sunlit.horizon.rgb;
    baked = half3(max(baked, room * (mapped ? fract(sunlit.leaves.y) * sunlit.shade.x / max(dot(room, LUMINANCE), 0.0001) : 0.0)));
    float lum = dot(baked, LUMINANCE);
    baked = half3(max(mix(vec3(lum), baked, sunlit.rig.z), vec3(0.0)));
    open = clamp(lum / max(sunlit.shade.x, 0.001), 0.0, 1.0);
    // The baked colour of a place in the shade holds the light that the
    // blocks around it send back. The maps hold their own sun too, which a
    // place in the sun leaves out.
    float most = mix(sunlit.maps.w, sunlit.shade.x, shadow * smoothstep(0.0, 0.1, facing));
    half3 back = half3(baked * min(1.0, most / max(lum, 0.0001)));
    // The bevels turn a part of each texel to a brighter or a darker sky.
    half3 sky = half3(sunlitSky(soft));
    float level = max(dot(sunlitSky(side), LUMINANCE), 0.0001);
    back = half3(back * (dot(sky, LUMINANCE) / level));
    // The sky keeps a share of the colour that the artists gave the place.
    half3 hueHere = half3(sunlitHue(baked + 0.0005));
    sky = half3(mix(sky, dot(sky, LUMINANCE) * hueHere, sunlit.rig.w));
    // A place that sees little of the sky has the light of its room.
    around = half3(mix(sky * open, back, mix(1.0, sunlit.shade.y, open)));
    if (mapped) warmth = half3(toLight(warmth * warmth));
    float warm = (warmth.r - warmth.b) / max(warmth.r, 0.0001);
    float hue = sunlit.skin.w;
    lampLit = half1(smoothstep(hue, hue + 0.4, warm) * (1.0 - shadow * smoothstep(0.0, 0.1, facing)));
    // The artists kept some places dark, such as things close to the camera
    // that frame a shot. A lamp does not undo that.
    kept = half1(notDark(lum));
    // A window without any light in the map stays a black hole, also when the
    // new sun is on it. Things behind it were never made to be seen.
    if (mapped) reached = half1(smoothstep(0.0, 0.007, lum / max(sunlit.shade.x, 0.001)));
    half3 lampLight = half3(baked * (sunlit.skin.z * (1.0 - 0.65 * blocks.cover) * (1.0 - 0.6 * blocks.hidden)));
    if (hue < 0.0) {
      // The sky adds itself to the light of the lamps, also where they left a
      // place black, but not where a light below zero made it black.
      lampLit = half1(1.0);
      float left = clamp(1.0 + 4.0 * min(taker.r, min(taker.g, taker.b)), 0.0, 1.0);
      lampLight += half3(sky * (left * mix(0.4, 1.0, open) * (1.0 - 0.8 * blocks.cover)));
    }
#if BOUNCE
    if (has > 0.0) {
      // Every bounce of the sun and of the glowing blocks. The baked light of
      // lamps that glow nowhere stays, and so do the dark places of the artists.
      vec3 own = bounced * mix(0.4, 1.0, kept);
      own *= dot(sky, LUMINANCE) / level;
      own = mix(own, dot(own, LUMINANCE) * hueHere, sunlit.rig.w);
      // Plants and thin things reach into cells without light.
      own = max(own, 0.45 * around);
      own *= reached;
      around = half3(mix(around, own, has));
      lampLit = half1(lampLit * mix(1.0, 0.6, has));
    }
#endif
    // All the light of lamps at a place has one level. The factor of the map
    // flickers with the flames of the scene, thus the levels are those of the map
    // alone. Their borders would run over the wall with it.
    float flicker = mapped ? pow(clamp(materialRow(M_LM).x, 0.1, 10.0), 4.4) : 1.0;
    float stepped = litLevel(sunlit.sun.w, blocks.flatLight * kept + dot(lampLight, LUMINANCE) * lampLit / flicker, g.footprint);
    blocks.light = half3(blocks.light * stepped);
    lampLight = half3(lampLight * stepped);
    around = half3(mix(around * (1.0 - thrown * sunlit.thrown.y), lampLight * (1.0 - thrown), lampLit));
  } else if (!v.character) {
    lamps = half3(lamps * (1.0 - thrown));
  }

  // A corner and the ground at feet, grass and blocks have less light from all
  // sides, and a little less of the lamps and of the sun.
  float corner = 1.0;
  if (sunlit.thrown.z > 0.0) {
    corner = contactLight(seen, v.character ? fract(sunlit.thrown.w) * 10.0 : sunlit.thrown.z);
    if (leaf) corner = mix(1.0, corner, 0.6);
    if (!v.character) {
      // The sun outshines a contact, whose dark looks like dirt on a bright
      // wall.
      float shone = dot(sunlit.colour.rgb, LUMINANCE) * facing * shadow * share * reached;
      corner = mix(corner, 1.0, 0.9 * smoothstep(0.05, 0.4, shone / max(shone + dot(around + lamps, LUMINANCE), 0.0001)));
    }
  }
  around = half3(around * corner);
  lamps = half3(lamps * corner);
  open *= corner;

  float taken = v.character ? sunlit.skin.y : mix(0.05, 1.0, mapped ? kept : notDark(dot(lamps, LUMINANCE)));
  // The light that shows a character is on the ground beside the lamps' too.
  taken *= (1.0 - thrown) * mix(1.0, corner, 0.15);
  blocks.light = half3(blocks.light * (taken * v.lamplight));
  blocks.specular = half3(blocks.specular * (taken * v.lamplight));

  vec3 sun = sunlit.colour.rgb * (share * reached * mix(1.0, corner, 0.15) * (1.0 - thrown * sunlit.thrown.y));
  if (v.character) {
    // The rig's light takes a share of the hue of the sun on its side and of
    // that of the sky on the other one and keeps its brightness.
    vec3 shade = sunlitSky(side);
    // The rig was placed for the shots of the game. From another side a
    // character is black without some light from all around.
    around = half3(shade * (sunlit.person.x * corner));
#if BOUNCE
    shade = mix(shade, bounced, has);
#endif
    vec3 hue = mix(sunlitHue(shade), sunlitHue(sunlit.colour.rgb), smoothstep(-0.1, 0.5, dot(l, side)));
    lamps = half3((mix(lamps, dot(lamps, LUMINANCE) * hue, sunlit.skin.x) * (sunlitSkin(ownShadow()) * sunlit.rig.x)) + shade * (1.0 - min(sunlit.rig.x, 1.0)));
  }
  if (shadow > 0.0) sun *= sunlitGlass(p + toCell, side);
  vec3 diffuse = lamps + around + sun * (facing * shadow) + blocks.light;
  // The rough grain of a block shades its dark texels and colours what it
  // scatters, as in mesh_lit.
  float grain = smoothstep(0.3, 0.8, roughness) * (1.0 - v.metalness);
  float strongest = max(albedo.r, max(albedo.g, albedo.b));
  vec3 tint = mix(vec3(1.0), albedo / max(strongest, 0.001), leaf ? 0.9 : 0.35);
  half3 gleam = half3(mix(vec3(1.0), tint * here * (0.4 + 0.8 * bright), max(grain, leaf ? 0.8 : 0.0)));
  vec3 specular = vec3(0.0);
  if (shadow > 0.0) {
    specular = sunlitHighlight(f0, roughness, normal, toEye, l) * gleam * sun *
               (shadow * smoothstep(0.0, 0.05, dot(l, side)) * sunlit.colour.w * (leaf ? 0.4 : 1.0));
  }
  specular += blocks.specular * gleam * sunlit.colour.w;
  // The narrow sides between the blocks of a crown have no shine of their own.
  if (leaf) specular *= smoothstep(0.0, 0.35, dot(side, toEye));
  if (leaf) {
    // The sun falls through the leaves before the place, less the more there
    // are of them, and most of it goes on in its direction.
    float leaves = sunlitBehind(p + toCell, side * 0.5) * sunlit.leaves.y;
    float glare = clamp(-dot(toEye, l), 0.0, 1.0);
    float behind = 1.0 - smoothstep(0.0, 0.5, dot(l, side)) * shadow;
    diffuse += sun * (exp(-leaves / max(sunlit.leaves.x, 0.01)) * behind * v.subsurface * sunlit.ground.w * (0.35 + 0.5 * glare * glare));
  }
  vec3 mirrored = sunlitSky(reflect(-toEye, normal)) * open;
  // A metal has no diffuse colour and mirrors the brightest things of a room,
  // which are mostly white. In the blue of the shade alone gold is brown.
  vec3 room = max(mirrored, around);
  mirrored = mix(mirrored, vec3(1.8 * dot(room, LUMINANCE)), 0.8 * v.metalness);
  float polish = mix(1.0 - smoothstep(0.3, 0.8, roughness), 1.0, v.metalness);
  specular += sunlitSheen(f0, roughness, clamp(dot(normal, toEye), 0.0, 1.0)) * mirrored * (polish * sunlit.zenith.w);

  vec3 light = albedo * (1.0 - v.metalness) * diffuse + specular;
  vec3 glow = vec3(0.0);
  if (materialRow(M_LM).w > 0.0) glow = toLight(emissiveTexel(GetUV0()).rgb * d.rgb * materialRow(M_LM).w);
  if (FORM == 0 && materialRow(M_AUX).x > 0.5 && v.metalness > 0.0) {
    // The room around a metal lights the gold in halls whose baked map is black
    // there. Each texel mirrors it in one direction.
    vec3 from = normalize(p + g.u * toMiddle.x + g.v * toMiddle.y - (p + TtFrame(v_viewvector)));
    glow += sunlitRoomShare(albedo, v.metalness) * sunlitRoom(reflect(from, normal), around, lamps);
  }
  light += glow;
  // What the scene lights and glows by itself keeps its brightness.
  vec3 own = min(albedo * (lamps + around) + glow, light);
  if (v.emissive > 0.0) {
    // A texel keeps its hue and its place among the others up to the white of
    // the screen, as a plain clip there would make a portal or a lamp one bright
    // area. A deep orange such as that of lava takes a quarter of that clip,
    // which makes it hot. All of it would turn red lava yellow. Most of the hue
    // is the one that the texel has in the original,
    // whose lamps and grey textures have their colour from the light and the
    // glow on them.
    vec3 shines = albedo * v.emissive;
    float most = max(shines.r, max(shines.g, max(shines.b, 0.0001)));
    float hot = smoothstep(-0.3, 0.1, (shines.r - shines.b) / max(max(shines.r, shines.b), 0.0001));
    float deep = hot * smoothstep(0.75, 0.95, 1.0 - min(shines.r, min(shines.g, shines.b)) / most);
    vec3 shipped = lit4.rgb + emissiveTexel(GetUV0()).rgb * materialRow(M_LM).w;
    if (mapped) {
      vec4 lm = lightMapTexel();
      vec3 map = lm.rgb * materialRow(M_LM).x * lm.a;
      shipped += map * map;
    }
    shipped = toLight(min(shipped * d.rgb * materialRow(M_DIFFUSE_COLOR).rgb, vec3(1.0)));
    float brightest = max(shipped.r, max(shipped.g, shipped.b));
    // A grey texture has no hue of its own. A tenth of it would make a blue
    // portal pale.
    float theirs = mix(1.0, 0.9, smoothstep(0.1, 0.3, litVivid(albedo)));
    shines = mix(shines, shipped * (most / max(brightest, 0.0001)), theirs * smoothstep(0.0, 0.008, brightest));
    shines *= mix(1.0, 1.7, hot);
    most = max(shines.r, max(shines.g, max(shines.b, 0.0001)));
    float tone = most < 0.5 ? most : 0.5 + 0.6 * (1.0 - exp((0.5 - most) / 0.6));
    shines = mix(shines * (tone / most), min(shines, vec3(1.0)), 0.25 * deep);
    float lit = smoothstep(v.from - 0.04, v.from + 0.04, max(d.r, max(d.g, d.b)));
    light = mix(light, shines, lit);
    own = mix(own, shines, lit);
  }
  vec3 colour = toScreen(max(sunlitShoulder(light), own));

  float f = clamp((depth - materialRow(M_FOG_PARAMS).x) * materialRow(M_FOG_PARAMS).y, 0.0, 1.0) *
            materialRow(M_FOG_COLOR).a * materialRow(M_MISC).z;
  // The mist of the scene takes a share of the hue of the sky's horizon.
  vec3 mist = materialRow(M_FOG_COLOR).rgb;
  mist = mix(mist, dot(mist, LUMINANCE) * sunlitHue(toScreen(sunlit.horizon.rgb)), sunlit.rig.y);
  colour = mix(colour, mist, f);
  // The colour plane of the scene, as in TtColorCorrect. The original gives every
  // block the plane's one hue, which turns the leaves of a night grey. Here it
  // tints the hue of the texture, of plants more than of blocks.
  vec4 plane = materialRow(M_COLOR_PLANE);
  float hued = v.character ? 0.0 : leaf ? 0.8 : 0.4;
  vec3 ownHue = mix(vec3(1.0), min(sunlitHue(albedo + 0.01), vec3(2.0)), hued);
  colour += (1.0 - lit4.a) * plane.a * (dot(colour, LUMINANCE) * plane.rgb * ownHue - colour);
  frag_color = vec4(max(colour * materialRow(M_MISC).y, vec3(0.0)), 1.0);
  // The branch never runs. It keeps every input in the stage's interface.
  if (gl_FragCoord.x < -1.0) frag_color.r += v_tt_view.x + auxTexel(vec2(0.0)).x;
}
