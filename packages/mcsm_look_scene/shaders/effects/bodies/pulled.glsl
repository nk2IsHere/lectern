// A pulled draw's vertex as the runner draws it (prismarine's docs/areas/
// render.md "Pulled passes"). An instance of the draw is a cluster of the
// mesh's indices. Object and Instance are the rows of the instance, with
// the members of BufferObject and BufferInstance. The rows' structs and
// loaders are the text of mcsm_look's objectRow and instanceRow, which a test
// of tools/mcsm keeps equal.
struct ObjectRow {
  vec4 sWorldMatrix[3];
  vec4 sPrevWorldMatrix[3];
  float sObjectAlpha;
  float sObjectMaterialTime;
  float sRecieveShadowsIntensity;
  float sRecieveShadowsDoublesided;
  float sObjectBrushNearDetailBias;
  float sObjectBrushFarDetailBias;
  float sObjectBrushScale;
  float sObjectBrushScaleByVertex;
  vec3 sObjectDiffuseColor;
  float sObjectRimBumpDepth;
  vec3 sObjectReflectionColor;
  float sObjectReflectionMipCount;
  vec4 sEnlightenUVTransform;
  vec3 sReflectionMatrix0;
  float sReflectionIntensityShadow;
  vec3 sReflectionMatrix1;
  float _pad0;
  vec3 sReflectionMatrix2;
  float pad0;
  int sStencilRef;
  int sStencilMask;
  uint lightSet;
  uint flags;
  vec3 boundsMin;
  float _pad1;
  vec3 boundsMax;
  float _pad2;
};

layout(std430) readonly buffer RawPulledObjects { uint d[]; } pulledObjects;
ObjectRow loadObjectRow(uint row) {
  uint b = row * 68u;
  ObjectRow r;
  r.sWorldMatrix[0] = uintBitsToFloat(uvec4(pulledObjects.d[b + 0u], pulledObjects.d[b + 1u], pulledObjects.d[b + 2u], pulledObjects.d[b + 3u]));
  r.sWorldMatrix[1] = uintBitsToFloat(uvec4(pulledObjects.d[b + 4u], pulledObjects.d[b + 5u], pulledObjects.d[b + 6u], pulledObjects.d[b + 7u]));
  r.sWorldMatrix[2] = uintBitsToFloat(uvec4(pulledObjects.d[b + 8u], pulledObjects.d[b + 9u], pulledObjects.d[b + 10u], pulledObjects.d[b + 11u]));
  r.sPrevWorldMatrix[0] = uintBitsToFloat(uvec4(pulledObjects.d[b + 12u], pulledObjects.d[b + 13u], pulledObjects.d[b + 14u], pulledObjects.d[b + 15u]));
  r.sPrevWorldMatrix[1] = uintBitsToFloat(uvec4(pulledObjects.d[b + 16u], pulledObjects.d[b + 17u], pulledObjects.d[b + 18u], pulledObjects.d[b + 19u]));
  r.sPrevWorldMatrix[2] = uintBitsToFloat(uvec4(pulledObjects.d[b + 20u], pulledObjects.d[b + 21u], pulledObjects.d[b + 22u], pulledObjects.d[b + 23u]));
  r.sObjectAlpha = uintBitsToFloat(pulledObjects.d[b + 24u]);
  r.sObjectMaterialTime = uintBitsToFloat(pulledObjects.d[b + 25u]);
  r.sRecieveShadowsIntensity = uintBitsToFloat(pulledObjects.d[b + 26u]);
  r.sRecieveShadowsDoublesided = uintBitsToFloat(pulledObjects.d[b + 27u]);
  r.sObjectBrushNearDetailBias = uintBitsToFloat(pulledObjects.d[b + 28u]);
  r.sObjectBrushFarDetailBias = uintBitsToFloat(pulledObjects.d[b + 29u]);
  r.sObjectBrushScale = uintBitsToFloat(pulledObjects.d[b + 30u]);
  r.sObjectBrushScaleByVertex = uintBitsToFloat(pulledObjects.d[b + 31u]);
  r.sObjectDiffuseColor = uintBitsToFloat(uvec3(pulledObjects.d[b + 32u], pulledObjects.d[b + 33u], pulledObjects.d[b + 34u]));
  r.sObjectRimBumpDepth = uintBitsToFloat(pulledObjects.d[b + 35u]);
  r.sObjectReflectionColor = uintBitsToFloat(uvec3(pulledObjects.d[b + 36u], pulledObjects.d[b + 37u], pulledObjects.d[b + 38u]));
  r.sObjectReflectionMipCount = uintBitsToFloat(pulledObjects.d[b + 39u]);
  r.sEnlightenUVTransform = uintBitsToFloat(uvec4(pulledObjects.d[b + 40u], pulledObjects.d[b + 41u], pulledObjects.d[b + 42u], pulledObjects.d[b + 43u]));
  r.sReflectionMatrix0 = uintBitsToFloat(uvec3(pulledObjects.d[b + 44u], pulledObjects.d[b + 45u], pulledObjects.d[b + 46u]));
  r.sReflectionIntensityShadow = uintBitsToFloat(pulledObjects.d[b + 47u]);
  r.sReflectionMatrix1 = uintBitsToFloat(uvec3(pulledObjects.d[b + 48u], pulledObjects.d[b + 49u], pulledObjects.d[b + 50u]));
  r.sReflectionMatrix2 = uintBitsToFloat(uvec3(pulledObjects.d[b + 52u], pulledObjects.d[b + 53u], pulledObjects.d[b + 54u]));
  r.pad0 = uintBitsToFloat(pulledObjects.d[b + 55u]);
  r.sStencilRef = int(pulledObjects.d[b + 56u]);
  r.sStencilMask = int(pulledObjects.d[b + 57u]);
  r.lightSet = pulledObjects.d[b + 58u];
  r.flags = pulledObjects.d[b + 59u];
  r.boundsMin = uintBitsToFloat(uvec3(pulledObjects.d[b + 60u], pulledObjects.d[b + 61u], pulledObjects.d[b + 62u]));
  r.boundsMax = uintBitsToFloat(uvec3(pulledObjects.d[b + 64u], pulledObjects.d[b + 65u], pulledObjects.d[b + 66u]));
  return r;
}
ObjectRow Object;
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

layout(std430) readonly buffer RawPulledClusters { uint d[]; } pulledClusters;
layout(std430) readonly buffer RawPoolIndices { uint d[]; } poolIndices;

// The cascade of a cascade pass's cluster, in the top bits of its word.
uint pulledCascade = 0u;

// Returns the index of this invocation's vertex in its batch and sets the
// rows and the cascade. Read Instance only after the call. Past the batch's end every vertex is its last index and the
// triangle is degenerate. A cluster has 64 triangles.
uint pullVertex() {
  uint instance = pulledClusters.d[gl_InstanceIndex * 2];
  uint cluster = pulledClusters.d[gl_InstanceIndex * 2 + 1];
  pulledCascade = cluster >> 28;
  cluster &= 268435455u;
  Instance = loadInstanceRow(instance);
  Object = loadObjectRow(Instance.object);
  uint local = min(cluster * 192u + uint(gl_VertexIndex), Instance.indexCount - 1u);
  return poolIndices.d[Instance.firstIndex + local];
}
