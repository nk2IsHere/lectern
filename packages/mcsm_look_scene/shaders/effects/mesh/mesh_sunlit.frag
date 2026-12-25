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
uniform texture2D sun_near;
uniform texture2D sun_far;
uniform texture2D sun_glass;
uniform texture2D key_shadow;
uniform texture2D view_occlusion;
#define SUNLIT_GLASS
#define SUNLIT_KEY

#include "bodies/four_lights.glsl"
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
uniform texture2D giSidesLamps;
#define LIGHTMAP 0
#include "bodies/look_sides.glsl"
#endif
#include "bodies/view_open.glsl"

const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

// The open share of the light under the characters' own shadows, which
// shadow/occlusion.frag has put into this pixel for its texel.
float ownShadow() {
  if (material_params.shadow.y < 0.5 || material_params.shadow.x < 0.5) return 1.0;
  float dark = texelFetch(tt_occlusion, ivec2(gl_FragCoord.xy), 0).a;
  return clamp(1.0 - dark / max(material_params.shadow.z, 0.001), 0.0, 1.0);
}

#if BOUNCE
// The light of the surroundings on a side at [p] and in w how sure it is. The
// shade in the open takes the hue of the sky.
vec4 aroundOf(vec3 p, vec3 side, vec3 toEye, bool cells) {
  float open = 0.0;
  vec4 near = cells ? sideLight(p, side, open) : vec4(0.0);
  if (near.w < 0.999) {
    vec4 probe = probeIrradiance(p, side, toEye);
    near.rgb = mix(probe.rgb / PI, near.rgb, near.w);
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
  v.emissive = 0.0;
#endif
  highp vec2 uv0 = GetUV0();
  vec4 ur = material_params.uv_rot;
  highp vec2 uv = vec2(uv0.x * ur.x + uv0.y * ur.z, uv0.x * ur.y + uv0.y * ur.w) *
                material_params.uv_xform.xy + material_params.uv_xform.zw;
  vec4 d, middleTexel;
  vec2 texels;
  diffuseTexels(uv, litUpper(uv), d, texels, middleTexel);
  if (FORM == 0 && material_params.detail_move.w > 0.5) {
    vec2 du = GetUV1();
    vec4 dx = material_params.detail_xform;
    vec4 dt = auxTexel(vec2(du.x * dx.x + du.y * dx.z, du.x * dx.y + du.y * dx.w) + material_params.detail_move.xy);
    d.rgb = mix(d.rgb, dt.rgb, dt.a * material_params.detail_move.z);
  }
  vec4 vc = material_params.mode.w > 0.5 ? GetVertexColor() : vec4(1.0);
  float a = d.a * vc.a * material_params.lm.z;
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) discard;

  vec3 p = TtFrame(GetWorldPosition());
  vec3 side = normalize(TtFrame(GetWorldNormal()));
  vec3 toEye = normalize(TtFrame(v_viewvector));
  vec3 albedo = toLight(d.rgb * material_params.diffuse_color.rgb);
  LitGrid g = litGridAt(uv, texels, -TtFrame(v_viewvector));
  vec2 per = sunlitCells(g), toMiddle = litToMiddle(g), centre = litWay(g, toMiddle);

  // The texel's height, its roughness and its bevel, as in mesh_lit.
  vec2 cell = floor(g.at) + 0.5;
  float here = litHeight(toLight(middleTexel.rgb));
  float bright = v.range.y > 0.0 ? litBright(v.range, here, 0.0) : 0.5;
  bright = mix(bright, 0.5, smoothstep(0.7, 1.4, g.footprint));
  float roughness = clamp(mix(v.darkRoughness, v.brightRoughness, bright), 0.05, 1.0);
  vec3 normal = side, soft = side;
  float relief = v.relief * sunlit.horizon.w * (1.0 - smoothstep(0.2, 0.45, g.footprint));
  if (relief > 0.0) {
    // A pixel is on the bevels towards the nearer neighbour of each direction.
    vec2 inside = fract(g.at), to = mix(vec2(-1.0), vec2(1.0), step(0.5, inside));
    bvec2 bevel = greaterThan(abs(inside - 0.5), vec2(0.25));
    vec4 besides, aboves;
    diffusePair((cell + vec2(to.x, 0.0)) * g.texel, (cell + vec2(0.0, to.y)) * g.texel, besides, aboves);
    float beside = bevel.x ? litHeight(toLight(besides.rgb)) : here;
    float above = bevel.y ? litHeight(toLight(aboves.rgb)) : here;
    vec2 slopes = 2.0 * to * vec2(litStep(here, beside), litStep(here, above));
    vec3 tilt = slopes.x * g.u / max(length(g.u), 1e-9) + slopes.y * g.v / max(length(g.v), 1e-9);
    normal = normalize(side - relief * tilt);
    soft = normalize(side - 0.33 * relief * tilt);
  }

  vec3 l = sunlit.sun.xyz;
  // Wool and snow let a little light through too, but are no plants.
  bool leaf = FORM == 0 ? v.subsurface > 0.3 : FORM == 2;
  bool mapped = FORM != 3 && material_params.mode.x > 0.5, outdoors = mapped || leaf && !v.character;
  float share = outdoors ? 1.0 : sunlit.shade.w;
  float facing = clamp(dot(l, soft), 0.0, 1.0) * smoothstep(0.0, 0.05, dot(l, side));
  float shadow = 0.0;
  // A character has one shade per texel, thus its light is that of the
  // texel's middle.
  vec2 middle = v.character ? centre : vec2(0.0);
  if (v.character) {
    p = litTexelAt(g, p, toMiddle);
    side = normalize(side + dFdx(side) * middle.x + dFdy(side) * middle.y);
    normal = soft = side;
    facing = clamp(dot(l, side), 0.0, 1.0);
    if (share > 0.0 && facing > 0.0) shadow = sunlitSoft(g, p, side);
  } else if (share > 0.0 && dot(l, side) > 0.0) {
    shadow = sunlitShadow(g, per, p, side);
  }

  vec3 f0 = mix(vec3(0.04), albedo, v.metalness);
  // The glowing blocks, on the middle of the texel where a pixel is smaller.
  vec3 shadeCell = v.character ? p : sunlitCell(g, per, p);
  vec3 place = v.character ? p : mix(shadeCell, p, smoothstep(0.7, 1.4, g.footprint));
  vec3 wideX = v.character ? g.u : g.footprint > 1.0 ? dFdx(p) : vec3(0.0);
  vec3 wideY = v.character ? g.v : g.footprint > 1.0 ? dFdy(p) : vec3(0.0);
  vec2 wide = v.character ? vec2(0.0) : litWideWay(g.at, litWideCells(sunlit.sun.w, g.u, g.v), g.dx, g.dy);
  vec3 lampPlace = wide == vec2(0.0) ? place : p + g.u * wide.x + g.v * wide.y;
  LampSum blocks = sunlitLamps(place, lampPlace, wideX, wideY, side, soft, normal, toEye, f0, roughness, v.character);
  // The shadow of a character takes a share of the light that the maps hold.
  float thrown = v.character ? 0.0 : sunlitKey(g, per, p, side) * sunlit.thrown.x;

  // The light of the scene's own lamps, which has no sun in it.
  vec4 lit4 = v_tt_light + dFdx(v_tt_light) * middle.x + dFdy(v_tt_light) * middle.y;
  if ((FORM == 0 || FORM == 3) && material_params.mode.y > 0.5) lit4 = TtLit(p, side, vc.rgb);
  // Some lights of a scene are below zero and take light from the baked map.
  vec3 taker = min(lit4.rgb, vec3(0.0));
  lit4 = max(lit4, vec4(0.0));
  vec3 lamps = toLight(lit4.rgb);
  vec3 around = vec3(0.0);
  float open = 0.0;
  // A baked place that is far more red than blue has the light of a lamp,
  // unless the sun is on it. The glowing blocks take the place of most of that
  // light around them. The rest is what the room sends back into their shadows.
  float lampLit = 0.0, kept = 1.0, reached = 1.0;
  if (outdoors) {
    // Grass without a map has its place's brightness in its own light.
    vec3 baked = lamps, warmth = lamps;
    lamps = mapped ? lamps * sunlit.shade.z : vec3(0.0);
    if (mapped) {
      // One light per texel, that of its middle, as a shadow in the map would
      // else have a soft edge.
      vec2 at = material_params.misc.x > 0.5 ? GetUV1() : GetUV0();
      vec2 way = g.footprint < 0.7 ? centre : vec2(0.0);
      vec3 places[9];
      lightAround(at + dFdx(at) * way.x + dFdy(at) * way.y, places);
      vec3 light = litHardLight(places, warmth) * material_params.lm.x;
      baked = toLight(max(light * light + taker, vec3(0.0)));
    }
    float lum = dot(baked, LUMINANCE);
    baked = max(mix(vec3(lum), baked, sunlit.rig.z), vec3(0.0));
    open = clamp(lum / max(sunlit.shade.x, 0.001), 0.0, 1.0);
    // The baked colour of a place in the shade holds the light that the
    // blocks around it send back. The maps hold their own sun too, which a
    // place in the sun leaves out.
    float most = mix(sunlit.maps.w, sunlit.shade.x, shadow * smoothstep(0.0, 0.1, facing));
    vec3 back = baked * min(1.0, most / max(lum, 0.0001));
    // The bevels turn a part of each texel to a brighter or a darker sky.
    vec3 sky = sunlitSky(soft);
    float level = max(dot(sunlitSky(side), LUMINANCE), 0.0001);
    back *= dot(sky, LUMINANCE) / level;
    // The sky keeps a share of the colour that the artists gave the place.
    vec3 hueHere = sunlitHue(baked + 0.0005);
    sky = mix(sky, dot(sky, LUMINANCE) * hueHere, sunlit.rig.w);
    // A place that sees little of the sky has the light of its room.
    around = mix(sky * open, back, mix(1.0, sunlit.shade.y, open));
    if (mapped) warmth = toLight(warmth * warmth);
    float warm = (warmth.r - warmth.b) / max(warmth.r, 0.0001);
    float hue = sunlit.skin.w;
    lampLit = smoothstep(hue, hue + 0.4, warm) * (1.0 - shadow * smoothstep(0.0, 0.1, facing));
    // The artists kept some places dark, such as things close to the camera
    // that frame a shot. A lamp does not undo that.
    kept = notDark(lum);
    // A window without any light in the map stays a black hole, also when the
    // new sun is on it. Things behind it were never made to be seen.
    if (mapped) reached = smoothstep(0.0, 0.007, lum / max(sunlit.shade.x, 0.001));
    vec3 lampLight = baked * (sunlit.skin.z * (1.0 - 0.65 * blocks.cover) * (1.0 - 0.6 * blocks.hidden));
    if (hue < 0.0) {
      // The sky adds itself to the light of the lamps, also where they left a
      // place black, but not where a light below zero made it black.
      lampLit = 1.0;
      float left = clamp(1.0 + 4.0 * min(taker.r, min(taker.g, taker.b)), 0.0, 1.0);
      lampLight += sky * (left * mix(0.4, 1.0, open) * (1.0 - 0.8 * blocks.cover));
    }
#if BOUNCE
    float has = bounceAt(p);
    if (has > 0.0) {
      // Every bounce of the sun and of the glowing blocks. The baked light of
      // lamps that glow nowhere stays, and so do the dark places of the artists.
      vec3 own = aroundOf(p, side, toEye, true).rgb * mix(0.4, 1.0, kept);
      own *= dot(sky, LUMINANCE) / level;
      own = mix(own, dot(own, LUMINANCE) * hueHere, sunlit.rig.w);
      // Plants and thin things reach into cells without light.
      own = max(own, 0.45 * around);
      own *= reached;
      around = mix(around, own, has);
      lampLit *= mix(1.0, 0.6, has);
    }
#endif
    // All the light of lamps at a place has one level.
    float stepped = litLevel(sunlit.sun.w, blocks.flatLight * kept + dot(lampLight, LUMINANCE) * lampLit, g.footprint);
    blocks.light *= stepped;
    lampLight *= stepped;
    around = mix(around * (1.0 - thrown * sunlit.thrown.y), lampLight * (1.0 - thrown), lampLit);
  } else if (!v.character) {
    lamps *= 1.0 - thrown;
  }

  // A corner and the ground at feet, grass and blocks have less light from all
  // sides, and a little less of the lamps and of the sun.
  float depth = dot(-v_viewvector, view_info.camera_forward.xyz), corner = 1.0;
  if (sunlit.thrown.z > 0.0) {
    bool hidden;
    float seen = viewOpen(g, depth, floor(sunlit.thrown.w), hidden);
#if BOUNCE
    if (!leaf && !v.character) seen = min(seen, blockOpen(place, p, side, hidden, g, depth, floor(sunlit.thrown.w)));
#endif
    corner = contactLight(seen, v.character ? fract(sunlit.thrown.w) * 10.0 : sunlit.thrown.z);
    if (leaf) corner = mix(1.0, corner, 0.6);
    if (!v.character) {
      // The sun outshines a contact, whose dark looks like dirt on a bright
      // wall.
      float shone = dot(sunlit.colour.rgb, LUMINANCE) * facing * shadow * share * reached;
      corner = mix(corner, 1.0, 0.9 * smoothstep(0.05, 0.4, shone / max(shone + dot(around + lamps, LUMINANCE), 0.0001)));
    }
  }
  around *= corner;
  lamps *= corner;
  open *= corner;

  float taken = v.character ? sunlit.skin.y : mix(0.05, 1.0, mapped ? kept : notDark(dot(lamps, LUMINANCE)));
  // The light that shows a character is on the ground beside the lamps' too.
  taken *= (1.0 - thrown) * mix(1.0, corner, 0.15);
  blocks.light *= taken * v.lamplight;
  blocks.specular *= taken * v.lamplight;

  vec3 sun = sunlit.colour.rgb * (share * reached * mix(1.0, corner, 0.15) * (1.0 - thrown * sunlit.thrown.y));
  if (v.character) {
    // The rig's light takes a share of the hue of the sun on its side and of
    // that of the sky on the other one and keeps its brightness.
    vec3 shade = sunlitSky(side);
#if BOUNCE
    float has = bounceAt(p);
    if (has > 0.0) shade = mix(shade, aroundOf(p, side, toEye, false).rgb, has);
#endif
    vec3 hue = mix(sunlitHue(shade), sunlitHue(sunlit.colour.rgb), smoothstep(-0.1, 0.5, dot(l, side)));
    lamps = mix(lamps, dot(lamps, LUMINANCE) * hue, sunlit.skin.x);
    lamps *= sunlitSkin(ownShadow()) * sunlit.rig.x;
    lamps += shade * (1.0 - min(sunlit.rig.x, 1.0));
  }
  if (shadow > 0.0) sun *= sunlitGlass(shadeCell, side);
  vec3 diffuse = lamps + around + sun * (facing * shadow) + blocks.light;
  // The rough grain of a block shades its dark texels and colours what it
  // scatters, as in mesh_lit.
  float grain = smoothstep(0.3, 0.8, roughness) * (1.0 - v.metalness);
  float strongest = max(albedo.r, max(albedo.g, albedo.b));
  vec3 tint = mix(vec3(1.0), albedo / max(strongest, 0.001), leaf ? 0.9 : 0.35);
  vec3 gleam = mix(vec3(1.0), tint * here * (0.4 + 0.8 * bright), max(grain, leaf ? 0.8 : 0.0));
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
    float leaves = sunlitBehind(shadeCell, side * 0.5) * sunlit.leaves.y;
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
  if (material_params.lm.w > 0.0) glow = toLight(emissiveTexel(GetUV0()).rgb * d.rgb * material_params.lm.w);
  if (FORM == 0 && material_params.aux.x > 0.5 && v.metalness > 0.0) {
    // The shine that the artists gave a metal by a map of a room. It lights the
    // gold in halls whose baked map is black there.
    vec3 r = reflect(-toEye, side);
    vec3 shine = auxTexel(r.xy * vec2(0.5, -0.5) + 0.5).rgb * (auxTexel(uv).a * material_params.spec.z);
    glow += toLight(shine) * (1.5 * v.metalness);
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
    vec3 shipped = lit4.rgb + emissiveTexel(GetUV0()).rgb * material_params.lm.w;
    if (mapped) {
      vec4 lm = lightTexel(material_params.misc.x > 0.5 ? GetUV1() : GetUV0());
      vec3 map = lm.rgb * material_params.lm.x * lm.a;
      shipped += map * map;
    }
    shipped = toLight(min(shipped * d.rgb * material_params.diffuse_color.rgb, vec3(1.0)));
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

  float f = clamp((depth - material_params.fog_params.x) * material_params.fog_params.y, 0.0, 1.0) *
            material_params.fog_color.a * material_params.misc.z;
  // The mist of the scene takes a share of the hue of the sky's horizon.
  vec3 mist = material_params.fog_color.rgb;
  mist = mix(mist, dot(mist, LUMINANCE) * sunlitHue(toScreen(sunlit.horizon.rgb)), sunlit.rig.y);
  colour = mix(colour, mist, f);
  // The colour plane of the scene, as in TtColorCorrect. The original gives every
  // block the plane's one hue, which turns the leaves of a night grey. Here it
  // tints the hue of the texture, of plants more than of blocks.
  vec4 plane = material_params.color_plane;
  float hued = v.character ? 0.0 : leaf ? 0.8 : 0.4;
  vec3 ownHue = mix(vec3(1.0), min(sunlitHue(albedo + 0.01), vec3(2.0)), hued);
  colour += (1.0 - lit4.a) * plane.a * (dot(colour, LUMINANCE) * plane.rgb * ownHue - colour);
  frag_color = vec4(max(colour * material_params.misc.y, vec3(0.0)), 1.0);
  // The branch never runs. It keeps every input in the stage's interface.
  if (gl_FragCoord.x < -1.0) frag_color.r += v_tt_view.x + auxTexel(vec2(0.0)).x;
}
