// The physically based values of a pixel. They come from the values that a
// look's table gives the base texture, which standardBlock packs into the
// bits of the standard block that the shipped programs leave at zero
// (mcsm_look's surface_look.dart, whose layout a test keeps equal), and from
// the texel itself.
const uint LIT_SPLIT = 16777216u;
const uint LIT_NO_GLOW = 33554432u;
const float LIT_BRIGHTEST = 8.0;

struct LitMaterial {
  vec3 normal;
  vec3 diffuse;
  // The reflectance at a right angle
  vec3 f0;
  float roughness;
  // The shares of the reflected sky and of the highlights that the surface
  // shows
  float polish;
  float gleam;
  vec3 emissive;
  float glow;
  // The colour of the light that comes through the surface, black for a
  // solid block
  vec3 through;
};

float litBits(uint word, int at, int count) {
  return float(bitfieldExtract(word, at, count)) / float((1u << uint(count)) - 1u);
}

// The brightness as the eye takes it, 0 to 1.
float litHeight(vec3 linear) {
  return sqrt(clamp(dot(linear, vec3(0.3, 0.59, 0.11)), 0.0, 1.0));
}

// The normal of a pixel whose brighter texels stand out of the block by
// [relief]. Each texel of a texture without filtering is one small facet.
// The coarser mip levels flatten the relief with the distance.
vec3 litRelief(SurfaceIn s, vec3 position, vec3 normal, float height, float relief) {
  vec2 at = standardCoordinates(s, STANDARD_FIELD_BASE);
  if (relief <= 0.0) return normal;
  vec2 dx = dFdx(at), dy = dFdy(at);
  float side = dx.x * dy.y - dx.y * dy.x;
  vec3 px = dFdx(position), py = dFdy(position);
  vec3 u = (px * dy.y - py * dx.y) * sign(side);
  vec3 v = (py * dx.x - px * dy.x) * sign(side);
  vec2 texel = 1.0 / vec2(textureSize(Sampler_sMaterialInput0, 0).xy);
  float right = litHeight(standardTexture(STANDARD_FIELD_BASE, at + vec2(texel.x, 0.0)).rgb);
  float down = litHeight(standardTexture(STANDARD_FIELD_BASE, at + vec2(0.0, texel.y)).rgb);
  vec2 slope = clamp(vec2(right, down) - height, -0.5, 0.5) * (relief * 2.0);
  return normalize(normal - slope.x * u / max(length(u), 1e-12) - slope.y * v / max(length(v), 1e-12));
}

// The values of a texel of a texture that mixes blocks, by its colour. White
// is quartz, strong yellow is gold, deep blue is lapis lazuli and black is
// obsidian or coal. The other colours keep the values of the table.
void litSplit(vec3 colour, inout float metal, inout float roughness) {
  vec3 c = sqrt(clamp(colour, 0.0, 1.0));
  float most = max(c.r, max(c.g, c.b)), least = min(c.r, min(c.g, c.b));
  float strong = (most - least) / max(most, 0.001);
  float white = smoothstep(0.78, 0.86, least);
  float gold = smoothstep(0.62, 0.72, strong) * smoothstep(0.8, 0.88, c.r) * smoothstep(0.6, 0.68, c.g);
  float blue = smoothstep(0.55, 0.7, strong) * step(c.r, c.b) * smoothstep(0.35, 0.5, c.b) * step(c.g, c.b);
  float black = 1.0 - smoothstep(0.12, 0.2, most);
  roughness = mix(roughness, 0.28, max(white, max(blue, black)));
  roughness = mix(roughness, 0.32, gold);
  metal = max(metal, gold);
}

LitMaterial litMaterial(SurfaceIn s, SurfaceOut m, vec3 position, vec3 normal) {
  LitMaterial o;
  uint y = Standard.bits.y, w = Standard.bits.w;
  float roughness = litBits(y, 10, 8), metal = litBits(y, 18, 7);
  float through = litBits(y, 25, 7), emissive = litBits(w, 9, 8) * 8.0;
  float variation = litBits(w, 17, 5), relief = litBits(w, 22, 5);
  float from = litBits(w, 27, 5);
  vec3 colour = clamp(m.albedo, 0.0, 1.0);
  float height = litHeight(colour);
  if (standardHas(LIT_SPLIT)) litSplit(colour, metal, roughness);
  if (FEATURE(SPECULAR_MAP) && standardHas(STANDARD_GLOSS_RED)) roughness += (0.5 - m.gloss) * 0.5;
  o.roughness = clamp(roughness + variation * (0.6 - height), 0.05, 1.0);
  o.normal = litRelief(s, position, normal, height, relief);
  o.diffuse = m.albedo * (1.0 - metal);
  o.f0 = mix(vec3(Scene.lookSurface.x), colour, metal);
  // The pits of a rough block shade each other. Its dark texels would turn
  // milky with the sky on them.
  float smoothness = 1.0 - o.roughness;
  o.gleam = mix(min(smoothness * 2.0, 1.0), 1.0, metal);
  o.polish = mix(smoothness * smoothness * (0.35 + 0.65 * height), 1.0, metal);
  o.through = colour * colour * through * 2.0 + colour * through * 0.5;
  float lit = emissive > 0.0 ? smoothstep(from - 0.08, from + 0.08, height) : 0.0;
  // An emissive map holds dim values beside its lamps, which stay dim.
  float lamp = smoothstep(0.35, 0.7, litHeight(m.emissive));
  o.emissive = m.emissive * mix(1.0, Scene.lookAmbient.w, lamp) + colour * (emissive * lit);
  o.glow = lit * min(emissive, 1.0);
  return o;
}
