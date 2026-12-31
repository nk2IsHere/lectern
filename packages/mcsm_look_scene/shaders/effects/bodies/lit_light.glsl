// The physically based light of a pixel over the lights of mesh_light.glsl.
// A light's value is the brightness of a white rough block that faces it, as
// in the shipped shading. The highlight has no division by pi for this
// reason. The diffuse light keeps the shipped terms, which keep the balance
// of the scene.
#include "bodies/look_mirror.glsl"

struct LitSum {
  half3 diffuse;
  half3 specular;
  // The share of a reflection of the screen that the surface asks for
  half1 mirrors;
};

// The highlight for light from [l] with the GGX distribution, Smith's height
// correlated visibility and Schlick's fresnel. The least width of the lobe
// stands for the size of the light.
vec3 litHighlight(LitMaterial m, vec3 v, vec3 l) {
  float nl = dot(m.normal, l);
  if (nl <= 0.0) return vec3(0.0);
  float a = max(m.roughness * m.roughness, 0.04);
  float a2 = a * a;
  vec3 h = normalize(v + l);
  // A rough side seen along its surface would turn into a plain mirror of
  // the light.
  float nv = max(dot(m.normal, v), 0.0001 + 0.3 * m.roughness * m.roughness);
  float nh = clamp(dot(m.normal, h), 0.0, 1.0), vh = clamp(dot(v, h), 0.0, 1.0);
  float d = (nh * a2 - nh) * nh + 1.0;
  float sum = nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2);
  float f = exp2((-5.55473 * vh - 6.98316) * vh);
  vec3 fresnel = m.f0 + (1.0 - m.f0) * f;
  return fresnel * (m.gleam * min(a2 / (d * d) * 0.5 / max(sum, 0.00001) * nl, 64.0));
}

// The share of the reflected sky at this angle, Karis's fit of the
// integrated BRDF.
vec3 litReflectance(vec3 f0, float roughness, float nv) {
  vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
  float a = min(r.x * r.x, exp2(-9.28 * nv)) * r.x + r.y;
  vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
  // A black metal has no reflection at the edge either. Water has all of its
  // own there, of which the plain sky shows a part.
  return f0 * ab.x + ab.y * clamp((REFLECT > 0.5 ? 50.0 : 20.0) * f0, 0.0, 1.0);
}

// The light that a surface of [roughness] reflects from direction [r], as a
// factor of the ambient light at the surface. It has a sky above, a bright
// band at the horizon and a ground. A smooth surface also shows a skyline of
// blocks and blocky clouds, which give a flat side of metal or glass a
// reflection that moves with the camera. OPEN_WATER leaves them
// and the ground out.
vec3 litSky(vec3 r, float roughness) {
  float soft = 0.02 + roughness * 0.8;
#ifdef OPEN_WATER
  r.y = abs(r.y);
#endif
  vec3 sky = mix(Scene.lookHorizon.rgb, Scene.lookZenith.rgb, smoothstep(0.0, 0.5 + roughness * 0.5, r.y));
#ifdef OPEN_WATER
  float clear = 0.0;
#else
  float clear = Scene.lookSurface.z * (1.0 - smoothstep(0.15, 0.6, roughness));
#endif
  if (clear > 0.0) {
    float edge = 0.005 + roughness * roughness;
    vec2 a = abs(r.xz);
    float side = max(max(a.x, a.y), 0.001);
    vec2 cloud = floor(r.xz / max(r.y, 0.05) * 1.5);
    float white = step(0.62, litNoise(cloud)) * smoothstep(0.15, 0.4, r.y);
    sky = mix(sky, Scene.lookHorizon.rgb * 1.15, white * clear * 0.6);
    // The direction on the four sides of a cube, cut into columns.
    float along = a.x > a.y ? r.z / side + sign(r.x) * 4.0 : r.x / side + sign(r.z) * 12.0;
    float column = floor(along * 9.0);
    float top = 0.6 * litNoise(vec2(column, 7.0)) * litNoise(vec2(floor(column / 4.0), 3.0)) - 0.03;
    float built = 1.0 - smoothstep(top - edge, top + edge, r.y / side);
    vec3 wall = Scene.lookGround.rgb * (0.4 + 0.9 * litNoise(vec2(column, floor(r.y / side * 9.0))));
    sky = mix(sky, wall, built * clear);
  }
  return mix(Scene.lookGround.rgb, sky, smoothstep(-soft, soft, r.y));
}

// The samples of a pixel that covers more than one cell, as shares of the
// pixel.
const vec2 LIT_INSIDE[4] = vec2[4](vec2(-0.375, -0.125), vec2(0.125, -0.375), vec2(0.375, 0.125), vec2(-0.125, 0.375));

// The cells on which the shadows of a side are read, on the grid of the base
// texture's texels. A cell is a texel, or the part or the group of texels
// that is closest to the look's cells per unit of length. [hard] is false
// for the smooth shadows of a look or a side without a texture. [count] is 1
// where a pixel takes the shadow of its one cell and 4 where the cells get
// narrower than a pixel. The mean of four hard compares keeps the edge sharp there.
struct LitCells {
  bool hard;
  int count;
  vec2 per;
};

LitCells litCells(LitGrid g) {
  LitCells c;
  c.hard = false;
  c.count = 1;
  c.per = vec2(1.0);
  float cells = Scene.lookLight.w;
  float lu = length(g.u), lv = length(g.v);
  if (cells <= 0.0 || lu <= 0.0 || lv <= 0.0) return c;
  c.per = exp2(round(log2(vec2(lu, lv) * cells)));
  vec2 dx = g.dx * c.per, dy = g.dy * c.per;
  c.count = max(dot(dx, dx), dot(dy, dy)) > 2.0 ? 4 : 1;
#if CIN_LIGHTING
  c.count = 1;
#else
  c.hard = true;
#endif
  return c;
}

// The centre of the cell at sample [i] of the pixel.
vec3 litPlace(LitGrid g, LitCells c, vec3 position, int i) {
  vec2 at = g.at;
  if (c.count > 1) at += LIT_INSIDE[i].x * g.dx + LIT_INSIDE[i].y * g.dy;
  vec2 away = (floor(at * c.per) + 0.5) / c.per - g.at;
  return position + g.u * away.x + g.v * away.y;
}

// The first of these places for the pixel itself, which [litPixel] sets.
vec3 litFirst;

// The middle of the cell of the lamps' light, the place itself without one.
vec3 litWide;
bool litCoarse;

// The brightness of the local lights on a side without relief.
float litFlat = 0.0;

// The key light on the pixel's cells by one compare each with the depth of
// the first cascade that holds the pixel, the share of the cells in the
// light in w and the colour that glass gives that light in rgb. The place is
// moved off the side by half a cell or a texel of the cascade. With [solid]
// false it reads the glass alone and takes the lightest of four texels. The
// gleams of a pane would lie on a face as dark patches.
vec4 litHardShadow(LitGrid g, LitCells cells, vec3 position, vec3 side, bool solid) {
  bool glass = textureSize(Sampler_sGlassShadow, 0).x > 1;
  if (LightEnv.sLightEnvKeyShadowArrayIndices == 0u || !solid && !glass) return vec4(1.0);
  int high = textureSize(Sampler_sCascadeDepth, 0).y;
  for (int c = 0; c < 4; c++) {
    vec4 ru = texelFetch(sBufferShadowCascades, c * 13 + 4);
    vec4 rv = texelFetch(sBufferShadowCascades, c * 13 + 5);
    vec4 rz = texelFetch(sBufferShadowCascades, c * 13 + 6);
    vec4 p = vec4(position, 1.0);
    vec3 at = vec3(dot(p, ru), dot(p, rv), dot(p, rz));
    if (min(min(at.x, at.y), at.z) < 0.0 || max(max(at.x, at.y), at.z) > 1.0) continue;
    float texel = 1.0 / (max(length(ru.xyz), 1e-6) * float(high));
    vec3 off = side * max(0.03, texel);
    vec4 open = vec4(0.0);
    int count = solid ? cells.count : 4;
    for (int i = 0; i < count; i++) {
      p.xyz = (solid ? litPlace(g, cells, position, i) : position) + off;
      vec2 place = vec2(dot(p, ru), dot(p, rv)) * float(high);
      if (!solid) place += LIT_INSIDE[i] * 16.0;
      ivec2 to = clamp(ivec2(place), ivec2(0), ivec2(high - 1));
      to.x += c * high;
      float z = dot(p, rz);
      if (solid && texelFetch(Sampler_sCascadeDepth, to, 0).x + 0.00005 < z) continue;
      vec4 pane = glass ? texelFetch(Sampler_sGlassShadow, to, 0) : vec4(1.0);
      pane.rgb = pane.w + 0.0002 < z ? pane.rgb : vec3(1.0);
      open = solid ? open + vec4(pane.rgb, 1.0) : max(open, vec4(pane.rgb, 1.0));
    }
    if (!solid) return open;
    return vec4(open.w > 0.0 ? open.rgb / open.w : vec3(1.0), open.w / float(count));
  }
  return vec4(1.0);
}

#if CIN_LIGHTING
// The share of the light that a shadow leaves a texel of a character. The
// soft shadow [soft] is read at the centre of the texel. A few levels keep a
// texel's shade steady while the character moves, and the least share keeps
// a face readable under its own hair.
float litSkinLevel(float soft) {
  float levels = float((Scene.lookSkin >> 8u) & 15u);
  // The way from one level to the next is long. A short one makes the texels of
  // a character that moves flash and turns rounding into speckles.
  float at = soft * levels;
  return levels > 0.0 ? (floor(at) + smoothstep(0.0, 1.0, fract(at))) / levels : soft;
}

// The factor that keeps a light of the brightness [bright] as it is up to
// [knee] and bends it toward [most] above that.
float litSoftLimit(float bright, float knee, float most) {
  if (bright <= knee) return 1.0;
  float room = max(most - knee, 0.001);
  return (knee + room * (1.0 - exp((knee - bright) / room))) / bright;
}

float litSkin(float soft) { return mix(1.0 - float(Scene.lookSkin & 255u) / 255.0, 1.0, litSkinLevel(soft)); }
#endif

float litEdge(float shadow) {
  return clamp((shadow - 0.5) * Scene.lookLight.z + 0.5, 0.0, 1.0);
}

// The key light's shadow in the look's style in w and the colour of the glass
// before the pixel in rgb.
vec4 litKeyShadow(LitGrid g, LitCells cells, vec3 position, vec3 side, vec3 toX, vec3 toY) {
  if (cells.hard) return litHardShadow(g, cells, position, side, true);
#if CIN_LIGHTING
  if (Scene.lookLight.w > 0.0) {
    // What stands farther away than a character is large, such as a house,
    // gives its whole shadow.
    vec3 place = litPlace(g, cells, position, 0);
    // The parts of the texel each take one compare.
    LitGrid still = g;
    still.u = still.v = half3(0.0);
    float far = 0.0;
    for (int i = 0; i < LIT_PARTS; i++) {
      far += litHardShadow(still, cells, litTexelAt(g, place, litPart(i) / cells.per) + LightEnv.sLightEnvKeyDirection, vec3(0.0), true).w;
    }
    far /= float(LIT_PARTS);
    float own = litSkin(cascadeShadow(place, place + toX, place + toY));
    return vec4(litHardShadow(g, cells, place, side, false).rgb, far * own);
  }
  float shadow = cascadeShadow(position, position + toX, position + toY);
#else
  float shadow = litEdge(cascadeShadow(position, position + toX, position + toY));
#endif
  return vec4(litHardShadow(g, cells, position, side, false).rgb, shadow);
}

// The colour of the glass before a pixel whose key light is in the lightmap.
vec3 keyColour = vec3(1.0);

void litKey(LitMaterial m, LitGrid g, LitCells cells, vec3 position, vec3 toEye, vec3 toX, vec3 toY,
            float ao, inout float keyShadow, inout LitSum sum) {
  vec3 l = LightEnv.sLightEnvKeyDirection;
  // A relief must not light a side that faces away.
  float front = smoothstep(0.0, 0.05, dot(l, m.side));
  float wrap = clamp(clamp(dot(l, m.diffuseNormal), 0.0, 1.0) * front * LightEnv.sLightEnvKeyWrap.x + LightEnv.sLightEnvKeyWrap.y, 0.0, 1.0);
  float strength = LightEnv.sLightEnvKeyShadowModulatedIntensity;
  // A side that the light does not reach needs no shadow, but for one that
  // darkens the other lights.
  vec4 through = vec4(1.0);
  if (wrap > 0.0 || front > 0.0 || strength > 0.0) through = litKeyShadow(g, cells, position, m.side, toX, toY);
  float shadow = through.w;
  if (strength > 0.0) {
    float facing = clamp(dot(l, m.side), 0.0, 1.0);
    keyShadow = min(exp2(log2(max(facing * (shadow - 1.0) + 1.0, 0.00001)) * strength), 1.0);
    shadow = 1.0;
    keyColour = mix(vec3(1.0), through.rgb, facing);
  }
  float visible = LightEnv.sKeyLightHBAOParam * (min(ao, shadow) - shadow) + shadow;
  vec3 light = LightEnv.sLightEnvKeyColor * unpackUnorm4x8(Scene.lookSun).rgb *
               (2.0 * LightEnv.sLightEnvKeyDiffuseIntensity * Scene.lookLight.x) * through.rgb;
  float falls = visible;
#ifdef OPEN_WATER
  // The light beside a shadow comes into the water under it.
  falls = 0.5 + 0.5 * visible;
#endif
  sum.diffuse += half3(m.diffuse * light * (wrap * falls));
  sum.specular += half3(litHighlight(m, toEye, l) * light * (visible * front * Scene.lookHorizon.w));
  float leaf = max(m.through.r, max(m.through.g, m.through.b));
  float behind = 1.0 - smoothstep(0.0, 0.5, dot(l, m.side));
  if (leaf > 0.0 && behind > 0.0) {
    // The block itself keeps the light from its far side. The place of its
    // near side is in the sun when the leaf is.
    float sunny = litKeyShadow(g, cells, position + l * 0.75, vec3(0.0), toX, toY).w;
    float glare = clamp(-dot(toEye, l), 0.0, 1.0);
    sum.diffuse += half3(m.through * light * (sunny * behind * Scene.lookGround.w * (0.2 + 0.4 * glare * glare)));
  }
}

// The shadow of a local light in layer [layer] of the shadow maps on the
// pixel's cells. The moments at full size are cut at one half, and the
// shipped bias against light that leaks stays in them.
float litHardLocal(LitGrid g, LitCells cells, Projection p, vec3 light, uint layer, vec3 position, vec3 side) {
  float open = 0.0;
  for (int i = 0; i < cells.count; i++) {
    vec4 from = vec4((i == 0 ? litFirst : litPlace(g, cells, position, i)) + side * 0.03 - light, 1.0);
    float iw = 1.0 / max(dot(from, p.w), 0.0001);
    vec2 at = clamp(vec2(dot(from, p.u), dot(from, p.v)) * iw, 0.0, 1.0) * p.atlas.xy + p.atlas.zw;
    vec4 stored = textureLod(sampler2DArray(Sampler_sEVSMShadow0, Sampler_sEVSMShadow0_S), vec3(at, float(layer)), 0.0);
    open += step(0.5, envShadow(stored, dot(from, p.depth) * iw));
  }
  return open / float(cells.count);
}

#include "bodies/lit_beam.glsl"

// One local light, whose terms are those of mesh_light's environmentLight.
void litLocal(uint i, LitMaterial m, LitGrid g, LitCells cells, vec3 position, vec3 toEye, vec3 toX, vec3 toY,
              float ao, inout float keyShadow, inout LitSum sum) {
  vec4 head = uintBitsToFloat(LightEnvDataHigh.sLightEnvPositionData[int(i)]);
  uint shape = LightEnvDataHigh.sLightEnvPositionData[int(i)].w;
  vec3 toLight = head.xyz - position;
  float d2 = dot(toLight, toLight), invRadius = lo16(shape);
  if (d2 * invRadius * invRadius >= 1.0) return;
  uvec4 c = LightEnvDataHigh.sLightEnvColorData[int(i)];
  if (c.y == 0xffffffffu) {
    if (hi16(shape) == 0.0) {
      litBeam(LightEnvDataHigh.sLightEnvDirectionData[int(i)], c, head.xyz, m, g, cells, position, toEye, sum);
      return;
    }
    // One without a highlight is a light for the air alone.
    if (hi16(c.z) == 0.0) return;
    // A glowing block gives a texel one shade.
    if (cells.count == 1) {
      toLight = head.xyz - litFirst;
      d2 = dot(toLight, toLight);
      if (d2 * invRadius * invRadius >= 1.0) return;
    }
  }
  bool spot = invRadius < 0.0;
  float rd = inversesqrt(d2);
  vec3 l = rd * toLight;
  // The light of a cell, which its shadow does not take part in.
  vec3 towards = l;
  float away = d2 * rd;
  if (litCoarse) {
    towards = head.xyz - litWide;
    away = max(length(towards), 0.001);
    towards /= away;
  }
  float cone = 1.0;
  if (spot) {
    uint w = LightEnvDataHigh.sLightEnvDirectionData[int(i)].w;
    vec3 axis = uintBitsToFloat(LightEnvDataHigh.sLightEnvDirectionData[int(i)]).xyz;
    float c = clamp(hi16(w) * (dot(-towards, axis) - lo16(w)), 0.0, 1.0);
    cone = c * c;
  }
  if (cone <= 0.0) return;
  float falloff = exp2(log2(1.0 - min(abs(invRadius) * away, 1.0)) * hi16(shape));
  uvec4 info = LightEnvDataHigh.sLightEnvShadowViewportData[int(i)];
  float wrap = clamp(clamp(dot(towards, m.diffuseNormal), 0.0, 1.0) * lo16(c.w) + hi16(c.w), 0.0, 1.0);
  // A light behind the side needs no shadow, but for one that darkens others.
  if (wrap <= 0.0 && dot(m.normal, l) <= 0.0 && (info.z == 65535u || hi16(info.w) <= 0.0)) return;
  vec3 gobo = vec3(1.0);
  float shadow = 1.0;
  if (int(info.z) != 65535) {
    Projection p = projection(i, info, l, spot);
    vec4 from = vec4(-toLight, 1.0);
    float iw = 1.0 / max(dot(from, p.w), 0.0001);
    vec2 at = vec2(dot(from, p.u), dot(from, p.v)) * iw;
    uint goboLayer = (info.z >> 8) & 0xffu, layer = info.z & 0xffu;
    vec2 gx = vec2(0.0), gy = vec2(0.0);
    if (goboLayer != 255u || layer != 255u && !cells.hard) {
      vec4 fx = vec4(toX - toLight, 1.0), fy = vec4(toY - toLight, 1.0);
      gx = vec2(dot(fx, p.u), dot(fx, p.v)) / max(dot(fx, p.w), 0.0001) - at;
      gy = vec2(dot(fy, p.u), dot(fy, p.v)) / max(dot(fy, p.w), 0.0001) - at;
    }
    if (goboLayer != 255u) {
      gobo = textureGrad(sampler2DArray(Sampler_sLightEnvShadowGoboMap, Sampler_sLightEnvShadowGoboMap_S),
                         vec3(at, float(goboLayer)), gx, gy).rgb;
    }
    if (layer != 255u && cells.hard) {
      shadow = litHardLocal(g, cells, p, head.xyz, layer, position, m.side);
    } else if (layer != 255u) {
      vec2 atlas = clamp(at, 0.0, 1.0) * p.atlas.xy + p.atlas.zw;
      vec4 stored = textureGrad(sampler2DArray(Sampler_sEVSMShadow0, Sampler_sEVSMShadow0_S),
                                vec3(atlas, float(layer)), gx * p.atlas.xy, gy * p.atlas.xy);
#if CIN_LIGHTING
      if (Scene.lookLight.w > 0.0) {
        from.xyz = litFirst - head.xyz;
        iw = 1.0 / max(dot(from, p.w), 0.0001);
        atlas = clamp(vec2(dot(from, p.u), dot(from, p.v)) * iw, 0.0, 1.0) * p.atlas.xy + p.atlas.zw;
        stored = textureLod(sampler2DArray(Sampler_sEVSMShadow0, Sampler_sEVSMShadow0_S), vec3(atlas, float(layer)), 0.0);
        // A lamp of the scene stays behind its wall. The character's own lights
        // keep the face readable.
        shadow = litSkinLevel(envShadow(stored, dot(from, p.depth) * iw));
      } else
#endif
      shadow = envShadow(stored, dot(from, p.depth) * iw);
    }
    // The shadow of a lamp of the look comes and goes with a fade.
    shadow = mix(shadow, 1.0, float((info.z >> 16) & 0xffu) * 0.003921569);
    float keyStrength = hi16(info.w);
    if (keyStrength > 0.0) {
      float facing = clamp(falloff * cone * dot(l, m.side), 0.0, 1.0);
      keyShadow = min(exp2(log2(max(facing * (shadow - 1.0) + 1.0, 0.00001)) * keyStrength), keyShadow);
      shadow = 1.0;
    }
  }
  float aoFlag = (info.w & 0x100u) != 0u ? 1.0 : 0.0;
  float visible = aoFlag * (min(ao, shadow) - shadow) + shadow;
  if (visible <= 0.0) return;
  vec3 colour = unpackUnorm4x8(c.x).rgb;
  vec3 light = colour * colour * gobo * (lo16(c.z) * visible * falloff * cone * Scene.lookLight.y);
#if CIN_LIGHTING
  // A torch in a character's own hand stands an arm's length from the face and
  // would burn it out. The light of a glowing block has a soft limit there.
  if (c.y == 0xffffffffu) {
    light *= litSoftLimit(dot(light, vec3(0.3, 0.59, 0.11)), 0.5, 1.0);
  }
#endif
  sum.diffuse += half3(m.diffuse * light * wrap);
  litFlat += dot(light, vec3(0.3, 0.59, 0.11)) * clamp(clamp(dot(towards, m.side), 0.0, 1.0) * lo16(c.w) + hi16(c.w), 0.0, 1.0);
  // A glowing block is larger than a point, whose highlight would be a star. One
  // on a rough side is less than a hundredth of the light there.
  float gleam = c.y == 0xffffffffu ? 0.12 * (1.0 - smoothstep(0.6, 0.8, m.roughness)) : 1.0;
  if (gleam > 0.0) sum.specular += half3(litHighlight(m, toEye, l) * light * (gleam * Scene.lookHorizon.w));
}

#if CIN_LIGHTING
// One light of a cinematic rig, whose terms are those of mesh_light's
// cinLight.
void litCin(LitMaterial m, vec4 colour, vec4 shape, vec4 direction, vec3 toEye, float ao, float shadow, inout LitSum sum) {
  float a = shape.w * (shadow - 1.0) + 1.0;
  float visible = direction.w * (min(ao, a) - a) + a;
  float n = clamp(dot(direction.xyz, m.diffuseNormal), 0.0, 1.0);
  vec3 light = colour.xyz * (visible * colour.w);
  sum.diffuse += half3(m.diffuse * light * clamp(n * shape.x + shape.y, 0.0, 1.0));
  sum.specular += half3(litHighlight(m, toEye, direction.xyz) * light * Scene.lookHorizon.w);
}
#endif

#ifndef OPEN_WATER
#define view_occlusion Sampler_HBAO
#include "bodies/view_open.glsl"
#endif

#if LIGHTMAP
// The baked light of mesh_light's lightmap for a texel of the block, with hard
// edges in its shadows.
vec3 litLightmap(LitGrid g, vec3 normal) {
  vec2 way = litWay(g, litToMiddle(g)), uv = lightUv.xy + dFdx(lightUv.xy) * way.x + dFdy(lightUv.xy) * way.y;
  vec2 step = 1.0 / vec2(textureSize(Sampler_sLightMap0, 0).xy);
  half3 light[9], hue;
  for (int i = 0; i < 9; i++) {
    vec4 c = textureLod(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv + LIT_AROUND[i] * step, 0.0), 0.0);
    light[i] = half3(c.rgb * (c.a * 6.0));
  }
  vec3 base = litHardLight(light, hue);
  vec4 sh = textureLod(sampler2DArray(Sampler_sLightMap0, Sampler_sLightMap0_S), vec3(uv, 1.0), 0.0) * 2.0 - 1.0;
  return base * base * max(dot(vec4(normal * 2.094395, 1.7724539), sh), 0.0);
}
#endif

LitSum litPixel(LitMaterial m, LitGrid g, vec3 position, vec3 toEye) {
  LitSum sum = LitSum(half3(0.0), half3(0.0), half1(0.0));
  LitCells cells = litCells(g);
  litFirst = litPlace(g, cells, position, 0);
#if CIN_LIGHTING
  litCoarse = false;
#else
  vec2 wide = litWideCells(Scene.lookLight.w, g.u, g.v), way = litWideWay(g.at, wide, g.dx, g.dy);
  litCoarse = wide.x > 0.0;
  litWide = position + g.u * way.x + g.v * way.y;
#endif
  // The dark of a contact, one value per texel (bodies/view_open.glsl). It is
  // weak on a character, whose face must stay clear.
  float contact = 1.0;
#ifdef OPEN_WATER
  contact = pow(max(ambientOcclusion(gl_FragCoord.xy), 0.001), float(Scene.lookWater >> 24u) / 63.0);
#else
#if CIN_LIGHTING
  float power = float((Scene.lookSkin >> 16u) & 255u) / 63.0;
#else
  float power = float(Scene.lookWater >> 24u) / 63.0;
#endif
  if (standardDraws(STANDARD_HBAO) && power > 0.0) {
    float scale = round(1.0 / (Camera.sBackbufferParams.x * float(textureSize(Sampler_HBAO, 0).x)));
    // The game's depth is a share of the camera's reach.
    bool hidden;
    float seen = viewOpen(g, depth.w * Camera.sCameraFar, max(scale, 1.0), hidden);
#if BOUNCE && !CIN_LIGHTING
    seen = min(seen, blockOpen(litFirst, position, m.side, hidden, g, depth.w * Camera.sCameraFar, max(scale, 1.0)));
#endif
    contact = contactLight(seen, power);
  }
#endif
#if CIN_LIGHTING
  float ao = contact;
#else
  float ao = 1.0;
#endif
  vec3 toX = dFdxCoarse(position), toY = dFdyCoarse(position);
  float keyShadow = 1.0;
  if (FEATURE(ENV_KEY_LIGHT)) litKey(m, g, cells, position, toEye, toX, toY, ao, keyShadow, sum);
  vec2 depthParameters = texelFetch(sLightEnvDepthParameters, 0).xy;
  float slice = min(max(log2(depth.w) * depthParameters.x + depthParameters.y, 0.0), 16.0);
  ivec3 cell = ivec3(ivec2(gl_FragCoord.xy) >> 5, int(slice));
  uvec4 mask = texelFetch(Sampler_sLightGrid, cell, 0) & LightEnv.sLightEnvValidLightMask;
#if CIN_LIGHTING
  // A rig that leaves the scene's lights out takes the glowing blocks alone.
  bool alone = LightCin.sLightCinLightEnvIntensity <= 0.0;
  float blocks = float((Scene.lookSkin >> 12u) & 15u) / 15.0;
  if (alone && blocks <= 0.0) mask = uvec4(0u);
#endif
  // One loop over the four words, as a loop inside of another one would put the
  // whole light into the program four times.
  vec3 before = sum.diffuse;
  uint bits = mask.x;
  for (int word = 0; word < 4;) {
    if (bits == 0u) {
      word++;
      bits = word == 1 ? mask.y : word == 2 ? mask.z : mask.w;
      continue;
    }
    int bit = findLSB(bits);
    bits &= bits - 1u;
#if CIN_LIGHTING
    if (alone && LightEnvDataHigh.sLightEnvColorData[bit + word * 32].y != 0xffffffffu) continue;
#endif
    litLocal(uint(bit + word * 32), m, g, cells, position, toEye, toX, toY, ao, keyShadow, sum);
  }
#if !CIN_LIGHTING
  // All the light of lamps at a place has one level.
  sum.diffuse = half3(before + (sum.diffuse - before) * litLevel(Scene.lookLight.w, litFlat, g.footprint));
#endif
#ifndef OPEN_WATER
  float under = float(Scene.lookCaustics >> 24u) / 126.0;
  if (under > 0.0) {
    under *= mix(0.15, 1.0, step(0.7, m.side.y));
    // The first cell of the pixel. Without a style of cells it is a texel.
    float line = causticsAt(litFirst.xz + litFirst.y * 0.3, Scene.sMaterialSceneTime, length(toX) + length(toY));
    sum.diffuse = half3(sum.diffuse * (1.0 + under * (2.2 * line - 0.5)));
  }
#endif
  sum.diffuse = half3(sum.diffuse * keyShadow);
  sum.specular = half3(sum.specular * keyShadow);
#if !CIN_LIGHTING
  // A place in the light of the sun or of a lamp loses a little of it.
  sum.diffuse = half3(sum.diffuse * (mix(1.0, contact, 0.15)));
  sum.specular = half3(sum.specular * contact);
#endif

  // The light of the surroundings reads the side of the block without its
  // relief. Its colour depends on the direction, which would tint the
  // borders of the texels.
  float scale = LightEnv.sLightEnvEnlightenIntensity;
#if CIN_LIGHTING
  float lamps = alone ? blocks : LightCin.sLightCinLightEnvIntensity;
  sum.diffuse = half3(sum.diffuse * lamps);
  sum.specular = half3(sum.specular * lamps);
  float cin = cinShadow(Scene.lookLight.w > 0.0 ? litFirst : position);
  if (Scene.lookLight.w > 0.0) cin = litSkin(cin);
  float rig = float(Scene.lookSun >> 24u) / 63.0;
  litCin(m, vec4(LightCin.sLightCinColor0, LightCin.sLightCinDiffuseIntensity0 * rig),
         vec4(LightCin.sLightCinWrap0, LightCin.sLightCinSpecularIntensity0 * rig, LightCin.sLightCinShadowIntensity0),
         vec4(LightCin.sLightCinDirection0, LightCin.sLightCinAmbientOcclusion0), toEye, ao, cin, sum);
  litCin(m, vec4(LightCin.sLightCinColor1, LightCin.sLightCinDiffuseIntensity1 * rig),
         vec4(LightCin.sLightCinWrap1, LightCin.sLightCinSpecularIntensity1 * rig, LightCin.sLightCinShadowIntensity1),
         vec4(LightCin.sLightCinDirection1, LightCin.sLightCinAmbientOcclusion1), toEye, ao, cin, sum);
  litCin(m, vec4(LightCin.sLightCinColor2, LightCin.sLightCinDiffuseIntensity2 * rig),
         vec4(LightCin.sLightCinWrap2, LightCin.sLightCinSpecularIntensity2 * rig, LightCin.sLightCinShadowIntensity2),
         vec4(LightCin.sLightCinDirection2, LightCin.sLightCinAmbientOcclusion2), toEye, ao, cin, sum);
  scale *= LightCin.sLightCinEnlightenIntensity;
#endif
#if BOUNCE
  // The sides of the cells hold the light of the sky and of every bounce. What
  // has no cell, such as a character, takes the light of the probes in the open,
  // whose irradiance over pi is the brightness of a white side. These have the
  // lamps of the lightmaps too.
  vec3 own = vec3(0.0);
  float inOpen = 0.0, bright = dot(Scene.lookAmbient.rgb, vec3(0.3, 0.59, 0.11));
  float has = bounceAt(position);
  if (has > 0.0) {
    vec4 near = vec4(0.0);
    float sky = 0.0;
#if !CIN_LIGHTING
    near = sideLight(position, m.side, sky);
#endif
    if (near.w < 0.999) {
      vec4 probe = probeIrradiance(position, m.side, toEye);
      near.rgb = mix(probe.rgb / PI, near.rgb, near.w);
      sky = mix(probe.a, sky, near.w);
    }
    own = near.rgb * cb4.probeLamps.y;
    own *= mix(vec3(1.0), Scene.lookAmbient.rgb / max(bright, 0.001), cb4.probeLamps.z);
    // The ground in the sun would turn every shade in the open to its own
    // colour. The sky wins there, and the blocks show close to them, where
    // they hide it.
    inOpen = BOUNCE_SKY.w * smoothstep(0.02, 0.2, sky);
    own = mix(own, dot(own, vec3(0.3, 0.59, 0.11)) * BOUNCE_SKY.rgb, inOpen);
    // A share of the scene's own ambient colours keeps its mood in the shade.
    own += ambient(m.side) * (scale * cb4.probeLamps.w) * Scene.lookAmbient.rgb;
  }
#endif
  vec3 around = vec3(0.0);
#if BOUNCE
  // The light of the scene itself stays until this one has faded in.
  if (has < 1.0)
#endif
#if ENLIGHTEN
  around = enlighten(m.side, scale) + ambientLight.xyz;
#else
  around = ambient(m.side) * scale;
#endif
#if LIGHTMAP
  vec3 baked = litLightmap(g, m.side) * keyColour * keyShadow;
  around += baked;
#if BOUNCE
  // The mood gives its hue to the lamps in the open alone. In a room they keep
  // their own.
  own += baked * mix(vec3(bright), Scene.lookAmbient.rgb, inOpen);
#endif
#endif
  around *= Scene.lookAmbient.rgb;
#if BOUNCE
  around = mix(around, own, has);
#endif
#if !CIN_LIGHTING
  // The sun and the lamps outshine a contact, whose dark looks like dirt on a
  // bright wall.
  vec3 direct = sum.diffuse, shade = m.diffuse * around;
  float shone = dot(direct, vec3(0.3, 0.59, 0.11));
  contact = mix(contact, 1.0, 0.9 * smoothstep(0.03, 0.3, shone / max(shone + dot(shade, vec3(0.3, 0.59, 0.11)), 0.0001)));
#endif
  around *= contact;
#if CIN_LIGHTING
  if (LightCin.sLightCinLightEnvIntensity <= 0.0) around *= float(Scene.lookSkin >> 24u) / 63.0;
#endif
  sum.diffuse += half3(m.diffuse * around);

  if (REFLECT > 0.5 && m.roughness < 0.75) toEye = normalize(Camera.sCameraPosition - m.from);
  float nv = clamp(dot(m.mirror, toEye), 0.0, 1.0);
  float grey = dot(around, vec3(0.3, 0.59, 0.11));
  vec3 to = reflect(-toEye, m.mirror);
  vec3 share = litReflectance(m.f0, m.roughness, nv) * (m.polish * Scene.lookZenith.w);
  vec4 seen = vec4(0.0);
#if MIRROR_NOW
  float drawn = abs(Scene.lookMirror);
#else
  float drawn = max(Scene.lookMirror, 0.0);
#endif
  if (REFLECT > 0.5) {
    // A rough or a weak reflection shows no more than the colour of the sky.
    sum.mirrors = half1((1.0 - smoothstep(0.55, 0.75, m.roughness)) * smoothstep(0.03, 0.08, max(share.r, max(share.g, share.b))));
    drawn *= sum.mirrors;
    if (drawn > 0.0) {
      // The ray must leave the side of the block.
      vec3 leaves = reflect(-toEye, m.plane);
      leaves = normalize(leaves + m.side * max(0.02 - dot(leaves, m.side), 0.0));
#ifdef OPEN_WATER
      mirrorCalm = dot(toEye, m.side);
#endif
      seen = mirrorOf(m.from, leaves, m.roughness * m.roughness, m.wide, m.shift);
      seen.a *= drawn;
    }
  }
  vec3 sky = seen.rgb;
  if (seen.a < 0.99 && share != vec3(0.0)) {
    vec3 brightness = mix(vec3(grey), around, 0.5);
#ifdef OPEN_WATER
    // The water shows the sky over a place in the shade too, whose brightness
    // follows the key light's.
    float day = dot(LightEnv.sLightEnvKeyColor, vec3(0.3, 0.59, 0.11)) * LightEnv.sLightEnvKeyDiffuseIntensity;
    if (FEATURE(ENV_KEY_LIGHT)) brightness = max(brightness, vec3(0.3 * day));
#endif
    vec3 above = max(litSky(to, m.roughness) - m.clear * Scene.lookGround.rgb, vec3(0.0)) * brightness;
#ifdef OPEN_WATER
    // The scene's fog gives the colour of the horizon, by its share of the
    // farthest things.
    above = mix(above, LightEnv.sLightEnvFogColor, (1.0 - LightEnv.sLightEnvFogMinOpacity) * exp2(-4.0 * abs(to.y)));
#endif
    sky = mix(above, seen.rgb, seen.a);
  }
  sum.specular += half3(share * sky);
  return sum;
}
