// The material's textures of a mesh drawn with four lights in a pulled pass.
// Each is an array of the bucket's table read at the material's layer. The
// material table holds the layer words at the material's texture offset
// (vPulledMaterial.z) in the order diffuse, light, emissive and auxiliary map.
#include "bodies/pulled_table.glsl"
uniform sampler s0;
#define diffuse_map_S s0
uniform sampler s1;
#define light_map_S s1
uniform sampler s2;
#define emissive_map_S s2
uniform sampler s3;
#define aux_map_S s3

vec4 diffuseTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][0], diffuse_map_S, uv);
}
vec4 lightTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][1], light_map_S, uv);
}
vec4 emissiveTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][2], emissive_map_S, uv);
}
vec4 auxTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][3], aux_map_S, uv);
}
