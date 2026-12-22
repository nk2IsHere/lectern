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
