// The material's textures of a mesh drawn with four lights in a pulled pass.
// Each is a texture array read at the material's layer, which the material
// table holds at the material's texture offset (vPulledMaterial.z) in the
// order diffuse, light, emissive and auxiliary map.
uniform texture2DArray diffuse_map;
uniform sampler s0;
#define diffuse_map_S s0
uniform texture2DArray light_map;
uniform sampler s1;
#define light_map_S s1
uniform texture2DArray emissive_map;
uniform sampler s2;
#define emissive_map_S s2
uniform texture2DArray aux_map;
uniform sampler s3;
#define aux_map_S s3

vec4 diffuseTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][0]);
  return texture(sampler2DArray(diffuse_map, diffuse_map_S), vec3(uv, layer));
}
vec4 lightTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][1]);
  return texture(sampler2DArray(light_map, light_map_S), vec3(uv, layer));
}
vec4 emissiveTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][2]);
  return texture(sampler2DArray(emissive_map, emissive_map_S), vec3(uv, layer));
}
vec4 auxTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][3]);
  return texture(sampler2DArray(aux_map, aux_map_S), vec3(uv, layer));
}
