// The physically based values of a pixel. They come from the values that a
// look's table gives the base texture, which standardBlock packs into the
// bits of the standard block that the shipped programs leave at zero
// (mcsm_look's surface_look.dart, whose layout a test keeps equal), and from
// the texels. The colour of the texture stays as it is.
const uint LIT_INVERTED = 16777216u;
const uint LIT_NO_GLOW = 33554432u;
const uint LIT_AREA = 67108864u;
const uint LIT_GLASS = 134217728u;
const float LIT_BRIGHTEST = 8.0;
// The share of the relief that the diffuse light sees.
const float LIT_DIFFUSE_RELIEF = 0.33;

#include "bodies/lit_types.glsl"
#include "bodies/lit_texels.glsl"

// Whether the surface has the field [field], which none has in a form of its
// own.
bool litHas(uint field) { return FORM == 0.0 && standardHas(field); }

float litBits(uint word, int at, int count) {
  return float(bitfieldExtract(word, at, count)) / float((1u << uint(count)) - 1u);
}

// Whether the pixel is in the part of the texture that emits. The unused
// half of the base transform's second row holds its corners.
bool litEmits(LitGrid g) {
  if (!litHas(LIT_AREA)) return true;
  uvec2 area = uvec2(standardTransform(1).zw);
  vec2 low = vec2(area & 4095u) / 4095.0, high = vec2(area >> 12u) / 4095.0;
  vec2 at = fract(g.at * g.texel);
  return all(greaterThanEqual(at, low)) && all(lessThanEqual(at, high));
}

LitGrid litGrid(SurfaceIn s, vec3 position) {
  LitGrid g;
  vec2 size = vec2(textureSize(Sampler_sMaterialInput0, 0).xy);
  g.texel = 1.0 / size;
  g.at = standardCoordinates(s, STANDARD_FIELD_BASE) * size;
  vec2 dx = dFdx(g.at), dy = dFdy(g.at);
  g.dx = dx;
  g.dy = dy;
  vec3 px = dFdx(position), py = dFdy(position);
  float side = dx.x * dy.y - dx.y * dy.x;
  float scale = abs(side) > 1e-12 ? 1.0 / side : 0.0;
  g.u = (px * dy.y - py * dx.y) * scale;
  g.v = (py * dx.x - px * dy.x) * scale;
  g.footprint = max(length(dx), length(dy));
  return g;
}

// The texel of the base texture at [at] in texels, from mip level [level].
vec3 litTexel(LitGrid g, vec2 at, float level) {
#if PULLED
  float layer = float(pulledMaterials.data[pulledMaterial.y].x);
  return textureLod(sampler2DArray(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), vec3(at * g.texel, layer), level).rgb;
#else
  return textureLod(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), at * g.texel, level).rgb;
#endif
}

// The roughness and the metalness of a texel of an atlas of many blocks. The
// artists drew the metals and the glazed clay into its specular map [gloss],
// with bright texels where a block is smooth. Black and white mean that the
// map says nothing. The blocks around [mean] that are grey there are stone.
void litMixed(vec3 colour, vec3 around, float mean, float bright, float gloss, inout float roughness, inout float metal) {
  float stone = (1.0 - smoothstep(0.15, 0.25, litVivid(around))) * smoothstep(0.2, 0.3, mean) * (1.0 - smoothstep(0.65, 0.75, mean));
  roughness = mix(roughness, min(roughness, mix(0.85, 0.45, bright)), stone);
  float drawn = smoothstep(0.02, 0.05, gloss) * (1.0 - smoothstep(0.95, 0.99, gloss));
  // Glazed clay is white and smooth all over, iron has a dark ground. A metal
  // with mirrors for single texels would look like dirt.
  float plain = smoothstep(0.5, 0.6, gloss) * (1.0 - smoothstep(0.3, 0.45, litVivid(colour)));
  roughness = mix(roughness, mix(mix(0.65, 0.48, smoothstep(0.05, 0.7, gloss)), 0.25, plain), drawn);
  metal = mix(metal, 0.45 * (1.0 - plain), drawn);
}

// The lean of a pane of glass with the side [side]. Each block has its own
// and a soft wave in it.
vec3 litPane(vec3 side) {
  vec3 block = floor(world.xyz - side * 0.05);
  vec2 cell = vec2(block.x + block.z * 57.0, block.y);
  vec3 lean = vec3(litNoise(cell), litNoise(cell + 17.0), litNoise(cell + 31.0)) - 0.5;
  lean = lean * 0.05 + 0.012 * sin(world.yzx * vec3(5.1, 4.3, 4.7) + 6.2831 * lean);
  return lean - side * dot(lean, side);
}

LitMaterial litMaterial(SurfaceIn s, SurfaceOut m, LitGrid g, vec3 side, vec3 mapped) {
  LitMaterial o;
  uint y = Standard.bits.y, w = Standard.bits.w;
  float metal = litBits(y, 18, 7), through = FORM == 1.0 ? 0.0 : litBits(y, 25, 7);
  float emissive = FORM == 0.0 ? litBits(w, 9, 8) * 8.0 : 0.0, from = litBits(w, 27, 5);
  float relief = litBits(w, 22, 5) * 3.0 * Scene.lookSurface.w;
  vec3 colour = clamp(m.albedo, 0.0, 1.0);

  // The texel's own height among those of its texture or, in a texture of
  // many blocks, beside the mean one of the block around it.
  vec2 cell = floor(g.at) + 0.5;
  // Texels smaller than a pixel count by their mean, as each alone would
  // flicker.
  float pixel = sqrt(abs(g.dx.x * g.dy.y - g.dx.y * g.dy.x));
  float here = litHeight(litTexel(g, mix(cell, g.at, smoothstep(0.7, 1.4, pixel)), max(log2(max(pixel, 0.001)), 0.0)));
  // The unused half of the normal map's transform has the range of the
  // texture, a negative end for an atlas and zeros for one without a range.
  vec2 range = standardTransform(STANDARD_FIELD_NORMAL * 2 + 1).zw;
  vec3 around = FORM == 0.0 && range.y <= 0.0 ? litTexel(g, cell, 4.0) : vec3(0.0);
  float mean = litHeight(around), bright = litBright(range, here, mean);
  float roughness = mix(litBits(w, 17, 5), litBits(y, 10, 8), bright);
  bool glossed = FEATURE(SPECULAR_MAP) && standardHas(STANDARD_GLOSS_RED);
  if (FORM == 0.0 && range.y < 0.0) {
    if (!litHas(LIT_GLASS)) litMixed(colour, around, mean, bright, glossed ? m.gloss : 0.0, roughness, metal);
  } else if (glossed) {
    roughness += (0.5 - m.gloss) * 0.5;
  }
  o.roughness = clamp(roughness, 0.05, 1.0);

  o.side = side;
  o.normal = mapped;
  o.diffuseNormal = mapped;
  // The bevel ends before it gets smaller than a pixel.
  relief *= 1.0 - smoothstep(0.2, 0.45, g.footprint);
  // Most normal maps of the atlases are flat but for a few blocks. The flat
  // texels keep the bevel.
  if (relief > 0.0 && (!FEATURE(NORMAL_MAP) || dot(mapped, side) > 0.9998)) {
    // The nearer neighbour of each direction stands for both. The slope towards
    // the other one is 0 here.
    vec2 inside = fract(g.at), to = mix(vec2(-1.0), vec2(1.0), step(0.5, inside));
    float beside = litHeight(litTexel(g, cell + vec2(to.x, 0.0), 0.0)), above = litHeight(litTexel(g, cell + vec2(0.0, to.y), 0.0));
    vec2 slopes = litSlopes(inside, here, beside, beside, above, above);
    if (litHas(LIT_INVERTED)) slopes = -slopes;
    vec3 tilt = slopes.x * g.u / max(length(g.u), 1e-9) + slopes.y * g.v / max(length(g.v), 1e-9);
    o.normal = normalize(side - relief * tilt);
    o.diffuseNormal = normalize(side - LIT_DIFFUSE_RELIEF * relief * tilt);
  }

  float reflectance = Scene.lookSurface.x;
  o.clear = 0.0;
  if (litHas(LIT_GLASS)) {
    // Glass keeps its reflectance in the place of the metalness and its
    // refraction in the place of the light through a leaf. The opaque texels
    // of a see-through pane are its frame.
    float pane = litHas(STANDARD_ALPHA_BLEND) ? 1.0 - smoothstep(0.85, 0.98, m.alpha) : 1.0;
    reflectance = mix(reflectance, metal * 0.25, pane);
    o.roughness = mix(max(o.roughness, 0.5), o.roughness, pane);
    o.normal = normalize(o.normal + litPane(side) * pane);
    o.clear = pane;
    metal = 0.0;
    through = 0.0;
  }
  o.mirror = o.normal;
  o.plane = side;
  o.from = world.xyz;
  o.wide = 1.0;
  o.shift = vec2(0.0);
  if (REFLECT > 0.5 && o.roughness < 0.75) {
    // The centre of the texel while it is larger than a pixel. All texels of a
    // side mirror the scene in its one direction. They differ only by their
    // colour and their roughness.
    // A pane is flat for the sky too.
    if (litHas(LIT_GLASS)) o.mirror = side;
    vec2 off = (cell - g.at) * (1.0 - smoothstep(0.5, 1.0, g.footprint));
    o.wide = max(1.0 / max(pixel, 0.001), 1.0);
    float turn = g.dx.x * g.dy.y - g.dx.y * g.dy.x;
    if (abs(turn) > 1e-9) o.shift = vec2(off.x * g.dy.y - off.y * g.dy.x, g.dx.x * off.y - g.dx.y * off.x) / turn;
    o.from += off.x * g.u + off.y * g.v;
  }
  // The body of a see-through pane takes little of the brighter shade.
  o.diffuse = m.albedo * (1.0 - metal) * (litHas(STANDARD_ALPHA_BLEND) ? 1.0 - 0.35 * o.clear : 1.0);
  o.f0 = mix(vec3(reflectance), colour, metal);
  o.polish = mix(1.0 - smoothstep(0.3, 0.8, o.roughness), 1.0, metal);
  // The rough grain of a block shades its dark texels and colours what it
  // scatters. The texture stays visible in the sheen for this reason.
  float grain = smoothstep(0.3, 0.8, o.roughness) * (1.0 - metal);
  float strongest = sqrt(max(colour.r, max(colour.g, colour.b)));
  o.gleam = mix(vec3(1.0), mix(vec3(1.0), colour / max(strongest * strongest, 0.001), 0.35) * here * (0.4 + 0.8 * bright), grain);
  o.through = colour * through;
  // The strongest channel tells a pure red flame from the stone beside it.
  float lit = emissive > 0.0 && litEmits(g) ? smoothstep(from - 0.04, from + 0.04, strongest) : 0.0;
  // The table's light takes the place of the one that the game's own data
  // gives. The sum of both would bleach the colour of the block.
  float lamp = smoothstep(0.35, 0.7, litHeight(m.emissive)) * step(1.001, Scene.lookAmbient.w);
  o.emissive = m.emissive + lamp * ((m.emissive + 0.1) * Scene.lookAmbient.w - m.emissive);
  if (emissive > 0.0) {
    // A block that the game's own data makes glow in a colour, such as a
    // green sea lantern, keeps its hue.
    float own = max(m.emissive.r, max(m.emissive.g, m.emissive.b));
    vec3 hue = mix(vec3(1.0), m.emissive / max(own, 1e-4), 0.85 * smoothstep(0.02, 0.1, own));
    o.emissive = mix(min(m.emissive, colour), (colour + 0.03) * hue * emissive, lit);
  }
  o.glow = lit * min(emissive, 1.0);
  return o;
}
