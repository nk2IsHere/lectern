// The rows of a mesh's draw in a pulled pass (prismarine's
// docs/areas/render.md "Pulled passes"). An instance of the draw is a cluster
// of the mesh's indices. The object row holds the model transform and the
// instance colour, the instance row the draw's offsets into the pools and the
// material table. The rows' structs and loaders are the text of mcsm_look's
// ttObjectRow and instanceRow, which a test of tools/mcsm keeps equal. A
// skinned stage reads no object row.
#if !SKINNED
struct ObjectRow {
  vec4 model_transform_0;
  vec4 model_transform_1;
  vec4 model_transform_2;
  vec4 model_transform_3;
  vec4 instance_color;
  uint lightSet;
  uint flags;
  float _pad0;
  float _pad1;
  vec3 boundsMin;
  float _pad2;
  vec3 boundsMax;
  float _pad3;
};
layout(std430) readonly buffer RawPulledObjects { uint d[]; } pulledObjects;
ObjectRow loadObjectRow(uint row) {
  uint b = row * 32u;
  ObjectRow r;
  r.model_transform_0 = uintBitsToFloat(uvec4(pulledObjects.d[b + 0u], pulledObjects.d[b + 1u], pulledObjects.d[b + 2u], pulledObjects.d[b + 3u]));
  r.model_transform_1 = uintBitsToFloat(uvec4(pulledObjects.d[b + 4u], pulledObjects.d[b + 5u], pulledObjects.d[b + 6u], pulledObjects.d[b + 7u]));
  r.model_transform_2 = uintBitsToFloat(uvec4(pulledObjects.d[b + 8u], pulledObjects.d[b + 9u], pulledObjects.d[b + 10u], pulledObjects.d[b + 11u]));
  r.model_transform_3 = uintBitsToFloat(uvec4(pulledObjects.d[b + 12u], pulledObjects.d[b + 13u], pulledObjects.d[b + 14u], pulledObjects.d[b + 15u]));
  r.instance_color = uintBitsToFloat(uvec4(pulledObjects.d[b + 16u], pulledObjects.d[b + 17u], pulledObjects.d[b + 18u], pulledObjects.d[b + 19u]));
  r.lightSet = pulledObjects.d[b + 20u];
  r.flags = pulledObjects.d[b + 21u];
  r.boundsMin = uintBitsToFloat(uvec3(pulledObjects.d[b + 24u], pulledObjects.d[b + 25u], pulledObjects.d[b + 26u]));
  r.boundsMax = uintBitsToFloat(uvec3(pulledObjects.d[b + 28u], pulledObjects.d[b + 29u], pulledObjects.d[b + 30u]));
  return r;
}
ObjectRow object_row;
#define model_transform_0 object_row.model_transform_0
#define model_transform_1 object_row.model_transform_1
#define model_transform_2 object_row.model_transform_2
#define model_transform_3 object_row.model_transform_3
#define instance_color object_row.instance_color
#endif

struct InstanceRow {
  vec4 sLightmapTransform;
  vec4 sTexCoordTransform0;
  vec4 sTexCoordTransform1;
  vec4 sTexCoordTransform2;
  vec4 sTexCoordTransform3;
  vec3 sMeshPositionScale;
  float sBatchLightmapIntensity;
  vec3 sMeshPositionOffset;
  float sAlphaRef;
  vec3 sMeshPositionWScale;
  float sLightmapPageIndex;
  uint object;
  uint materialBase;
  uint materialMain;
  uint materialTextures;
  uint bucket;
  uint flags;
  uint firstIndex;
  uint indexCount;
  uint baseVertex;
  uint skinOutput;
  uint clusterBase;
  float _pad0;
  vec4 sphere;
};
layout(std430) readonly buffer RawPulledInstances { uint d[]; } pulledInstances;
InstanceRow loadInstanceRow(uint row) {
  uint b = row * 48u;
  InstanceRow r;
  r.sLightmapTransform = uintBitsToFloat(uvec4(pulledInstances.d[b + 0u], pulledInstances.d[b + 1u], pulledInstances.d[b + 2u], pulledInstances.d[b + 3u]));
  r.sTexCoordTransform0 = uintBitsToFloat(uvec4(pulledInstances.d[b + 4u], pulledInstances.d[b + 5u], pulledInstances.d[b + 6u], pulledInstances.d[b + 7u]));
  r.sTexCoordTransform1 = uintBitsToFloat(uvec4(pulledInstances.d[b + 8u], pulledInstances.d[b + 9u], pulledInstances.d[b + 10u], pulledInstances.d[b + 11u]));
  r.sTexCoordTransform2 = uintBitsToFloat(uvec4(pulledInstances.d[b + 12u], pulledInstances.d[b + 13u], pulledInstances.d[b + 14u], pulledInstances.d[b + 15u]));
  r.sTexCoordTransform3 = uintBitsToFloat(uvec4(pulledInstances.d[b + 16u], pulledInstances.d[b + 17u], pulledInstances.d[b + 18u], pulledInstances.d[b + 19u]));
  r.sMeshPositionScale = uintBitsToFloat(uvec3(pulledInstances.d[b + 20u], pulledInstances.d[b + 21u], pulledInstances.d[b + 22u]));
  r.sBatchLightmapIntensity = uintBitsToFloat(pulledInstances.d[b + 23u]);
  r.sMeshPositionOffset = uintBitsToFloat(uvec3(pulledInstances.d[b + 24u], pulledInstances.d[b + 25u], pulledInstances.d[b + 26u]));
  r.sAlphaRef = uintBitsToFloat(pulledInstances.d[b + 27u]);
  r.sMeshPositionWScale = uintBitsToFloat(uvec3(pulledInstances.d[b + 28u], pulledInstances.d[b + 29u], pulledInstances.d[b + 30u]));
  r.sLightmapPageIndex = uintBitsToFloat(pulledInstances.d[b + 31u]);
  r.object = pulledInstances.d[b + 32u];
  r.materialBase = pulledInstances.d[b + 33u];
  r.materialMain = pulledInstances.d[b + 34u];
  r.materialTextures = pulledInstances.d[b + 35u];
  r.bucket = pulledInstances.d[b + 36u];
  r.flags = pulledInstances.d[b + 37u];
  r.firstIndex = pulledInstances.d[b + 38u];
  r.indexCount = pulledInstances.d[b + 39u];
  r.baseVertex = pulledInstances.d[b + 40u];
  r.skinOutput = pulledInstances.d[b + 41u];
  r.clusterBase = pulledInstances.d[b + 42u];
  r.sphere = uintBitsToFloat(uvec4(pulledInstances.d[b + 44u], pulledInstances.d[b + 45u], pulledInstances.d[b + 46u], pulledInstances.d[b + 47u]));
  return r;
}
InstanceRow Instance;
#include "bodies/scene/pulled_materials.glsl"
layout(std430) readonly buffer RawPulledClusters { uint d[]; } pulledClusters;
layout(std430) readonly buffer RawPoolIndices { uint d[]; } poolIndices;
