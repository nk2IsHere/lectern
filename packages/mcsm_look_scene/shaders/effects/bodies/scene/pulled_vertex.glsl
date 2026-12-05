// The vertex inputs of a mesh's stage in pulled form, read from the cooked
// pools at the cluster's vertex by pullVertex, with the rows and the
// material's offsets (pulled_rows.glsl). An unskinned stage also draws a
// skinned mesh that the frame skinned once: with the instance's skin stride
// set, its position, normal and tangent are the skinning output's at its
// vertex (Frame/skin.comp's 10 floats). The stage's pixel stage reads the
// instance as vPulledInstance and the material's offsets as vPulledMaterial.
#include "bodies/scene/pulled_rows.glsl"

vec3 position;
vec3 normal;
vec2 texture_coords;
vec2 texture_coords_1;
vec4 color;
vec4 tangent;
#if SKINNED
vec4 joints;
vec4 weights;
#endif

layout(std430) readonly buffer RawPoolPOSITION { float d[]; } poolPOSITION;
layout(std430) readonly buffer RawPoolNORMAL { float d[]; } poolNORMAL;
layout(std430) readonly buffer RawPoolUV0 { float d[]; } poolUV0;
layout(std430) readonly buffer RawPoolUV1 { float d[]; } poolUV1;
layout(std430) readonly buffer RawPoolCOLOR0 { float d[]; } poolCOLOR0;
layout(std430) readonly buffer RawPoolTANGENT { float d[]; } poolTANGENT;
#if SKINNED
layout(std430) readonly buffer RawPoolJOINTS0 { float d[]; } poolJOINTS0;
layout(std430) readonly buffer RawPoolWEIGHTS0 { float d[]; } poolWEIGHTS0;
#else
layout(std430) readonly buffer RawSkinOut { float d[]; } skinOut;
#endif
layout(location = 15) flat out uint vPulledInstance;
layout(location = 14) flat out uvec4 vPulledMaterial;

// The branch that uses it never runs. It keeps every input in the stage's
// interface.
#define KEEP_ALIVE (gl_VertexIndex < 0 ? 1.0 : 0.0)

void pullVertex() {
  uint instance = pulledClusters.d[gl_InstanceIndex * 2];
  uint cluster = pulledClusters.d[gl_InstanceIndex * 2 + 1];
  vPulledInstance = instance;
  Instance = loadInstanceRow(instance);
#if !SKINNED
  object_row = loadObjectRow(Instance.object);
#endif
  PULL_MATERIAL_PARAMS(Instance.materialBase / 4u);
  vPulledMaterial = uvec4(Instance.materialBase, Instance.materialMain, Instance.materialTextures, 0u) / 4u;
  // Past the batch's end every vertex is its last index: degenerate.
  uint local = min(cluster * 192u + uint(gl_VertexIndex), Instance.indexCount - 1u);
  uint v = Instance.baseVertex + poolIndices.d[Instance.firstIndex + local];
  position = vec3(poolPOSITION.d[v * 3u], poolPOSITION.d[v * 3u + 1u], poolPOSITION.d[v * 3u + 2u]);
  normal = vec3(poolNORMAL.d[v * 3u], poolNORMAL.d[v * 3u + 1u], poolNORMAL.d[v * 3u + 2u]);
  texture_coords = vec2(poolUV0.d[v * 2u], poolUV0.d[v * 2u + 1u]);
  texture_coords_1 = vec2(poolUV1.d[v * 2u], poolUV1.d[v * 2u + 1u]);
  color = vec4(poolCOLOR0.d[v * 4u], poolCOLOR0.d[v * 4u + 1u], poolCOLOR0.d[v * 4u + 2u], poolCOLOR0.d[v * 4u + 3u]);
  tangent = vec4(poolTANGENT.d[v * 4u], poolTANGENT.d[v * 4u + 1u], poolTANGENT.d[v * 4u + 2u], poolTANGENT.d[v * 4u + 3u]);
#if SKINNED
  joints = vec4(poolJOINTS0.d[v * 4u], poolJOINTS0.d[v * 4u + 1u], poolJOINTS0.d[v * 4u + 2u], poolJOINTS0.d[v * 4u + 3u]);
  weights = vec4(poolWEIGHTS0.d[v * 4u], poolWEIGHTS0.d[v * 4u + 1u], poolWEIGHTS0.d[v * 4u + 2u], poolWEIGHTS0.d[v * 4u + 3u]);
#else
  uint skinStride = (Instance.flags >> 8u) & 0xffu;
  if (skinStride != 0u) {
    uint s = Instance.skinOutput + (v - Instance.baseVertex) * skinStride;
    position = vec3(skinOut.d[s + 0u], skinOut.d[s + 1u], skinOut.d[s + 2u]);
    normal = vec3(skinOut.d[s + 3u], skinOut.d[s + 4u], skinOut.d[s + 5u]);
    tangent = vec4(skinOut.d[s + 6u], skinOut.d[s + 7u], skinOut.d[s + 8u], skinOut.d[s + 9u]);
  }
#endif
}
