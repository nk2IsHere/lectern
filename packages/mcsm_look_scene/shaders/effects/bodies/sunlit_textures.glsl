// The base texture of a mesh drawn with four lights by the size and at a mip
// level, for the pulled passes (four_lights_textures.glsl).
#define SUNLIT_LEVEL(place, table) \
  case place: return textureLod(sampler2DArray(table, diffuse_map_S), vec3(uv, layer), level);
#define SUNLIT_SIZE(place, table) \
  case place: return vec2(textureSize(sampler2DArray(table, diffuse_map_S), 0).xy);

vec4 diffuseLevel(vec2 uv, float level) {
  uint word = pulledMaterials.data[vPulledMaterial.z + 0u][0];
  float layer = float(word & 65535u);
  switch (word >> 16) {
    SUNLIT_LEVEL(0u, pulledTable0)
    SUNLIT_LEVEL(1u, pulledTable1)
    SUNLIT_LEVEL(2u, pulledTable2)
    SUNLIT_LEVEL(3u, pulledTable3)
    SUNLIT_LEVEL(4u, pulledTable4)
    SUNLIT_LEVEL(5u, pulledTable5)
    SUNLIT_LEVEL(6u, pulledTable6)
    SUNLIT_LEVEL(7u, pulledTable7)
  }
  return vec4(0.0);
}

vec2 diffuseSize() {
  switch (pulledMaterials.data[vPulledMaterial.z + 0u][0] >> 16) {
    SUNLIT_SIZE(0u, pulledTable0)
    SUNLIT_SIZE(1u, pulledTable1)
    SUNLIT_SIZE(2u, pulledTable2)
    SUNLIT_SIZE(3u, pulledTable3)
    SUNLIT_SIZE(4u, pulledTable4)
    SUNLIT_SIZE(5u, pulledTable5)
    SUNLIT_SIZE(6u, pulledTable6)
    SUNLIT_SIZE(7u, pulledTable7)
  }
  return vec2(16.0);
}

// The base texture at [uv] in [texel], its size in [size] and in [middle] the
// texel that holds [at] at the first mip level. One choice of the table for all
// of them lets the reads go on side by side.
#define SUNLIT_TEXEL(place, table) \
  case place: \
    size = vec2(textureSize(sampler2DArray(table, diffuse_map_S), 0).xy); \
    texel = texture(sampler2DArray(table, diffuse_map_S), vec3(pulledTableEdge(uv, dx, dy, size), layer)); \
    middle = textureLod(sampler2DArray(table, diffuse_map_S), vec3((floor(at * size) + 0.5) * (1.0 / size), layer), 0.0); \
    break;

void diffuseTexels(vec2 uv, vec2 at, out vec4 texel, out vec2 size, out vec4 middle) {
  vec2 dx = dFdx(uv), dy = dFdy(uv);
  uint word = pulledMaterials.data[vPulledMaterial.z + 0u][0];
  float layer = float(word & 65535u);
  texel = middle = vec4(0.0);
  size = vec2(16.0);
  switch (word >> 16) {
    SUNLIT_TEXEL(0u, pulledTable0)
    SUNLIT_TEXEL(1u, pulledTable1)
    SUNLIT_TEXEL(2u, pulledTable2)
    SUNLIT_TEXEL(3u, pulledTable3)
    SUNLIT_TEXEL(4u, pulledTable4)
    SUNLIT_TEXEL(5u, pulledTable5)
    SUNLIT_TEXEL(6u, pulledTable6)
    SUNLIT_TEXEL(7u, pulledTable7)
  }
}

// Two places of the base texture at the first mip level.
#define SUNLIT_PAIR(place, table) \
  case place: \
    first = textureLod(sampler2DArray(table, diffuse_map_S), vec3(a, layer), 0.0); \
    second = textureLod(sampler2DArray(table, diffuse_map_S), vec3(b, layer), 0.0); \
    break;

void diffusePair(vec2 a, vec2 b, out vec4 first, out vec4 second) {
  uint word = pulledMaterials.data[vPulledMaterial.z + 0u][0];
  float layer = float(word & 65535u);
  first = second = vec4(0.0);
  switch (word >> 16) {
    SUNLIT_PAIR(0u, pulledTable0)
    SUNLIT_PAIR(1u, pulledTable1)
    SUNLIT_PAIR(2u, pulledTable2)
    SUNLIT_PAIR(3u, pulledTable3)
    SUNLIT_PAIR(4u, pulledTable4)
    SUNLIT_PAIR(5u, pulledTable5)
    SUNLIT_PAIR(6u, pulledTable6)
    SUNLIT_PAIR(7u, pulledTable7)
  }
}

#ifdef light_map_S
// The light of the baked map at [at] in the places of LIT_AROUND.
#define SUNLIT_LIGHT(place, table) \
  case place: \
    step = 1.0 / vec2(textureSize(sampler2DArray(table, light_map_S), 0).xy); \
    for (int i = 0; i < 9; i++) { \
      vec4 c = textureLod(sampler2DArray(table, light_map_S), vec3(at + LIT_AROUND[i] * step, layer), 0.0); \
      light[i] = half3(c.rgb * c.a); \
    } \
    break;

void lightAround(vec2 at, out half3 light[9]) {
  uint word = pulledMaterials.data[vPulledMaterial.z + 0u][1];
  float layer = float(word & 65535u);
  vec2 step;
  for (int i = 0; i < 9; i++) light[i] = half3(0.0);
  switch (word >> 16) {
    SUNLIT_LIGHT(0u, pulledTable0)
    SUNLIT_LIGHT(1u, pulledTable1)
    SUNLIT_LIGHT(2u, pulledTable2)
    SUNLIT_LIGHT(3u, pulledTable3)
    SUNLIT_LIGHT(4u, pulledTable4)
    SUNLIT_LIGHT(5u, pulledTable5)
    SUNLIT_LIGHT(6u, pulledTable6)
    SUNLIT_LIGHT(7u, pulledTable7)
  }
}
#endif
