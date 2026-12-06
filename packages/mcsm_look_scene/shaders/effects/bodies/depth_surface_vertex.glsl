// The vertex stage's part of a depth library form whose entries' custom
// surfaces test the alpha (LIBRARY_SURFACE): the coordinates, the vertex
// data, the world position, the normal and the tangent that the surface
// reads, as mesh_clustered's library forms pass them. The cook defines
// LIBRARY_UV0_LOCATION and LIBRARY_UV0_NAME for the first UV set,
// LIBRARY_UV1, LIBRARY_UV2 and LIBRARY_TANGENT with their locations and
// names for the second and third UV sets and the mesh's tangents, and
// LIBRARY_DATA for the entry's second UV function. A mesh without tangents
// takes the object's z axis.
#ifdef LIBRARY_SURFACE
#if PULLED
layout(std430) readonly buffer RawPoolUV0 { float d[]; } poolUV0;
vec2 libraryUv0In;
#else
layout(location = LIBRARY_UV0_LOCATION) in vec2 LIBRARY_UV0_NAME;
#define libraryUv0In LIBRARY_UV0_NAME
#endif
#if LIBRARY_UV1
#if PULLED
layout(std430) readonly buffer RawPoolUV1 { float d[]; } poolUV1;
vec2 libraryUv1In;
#else
layout(location = LIBRARY_UV1_LOCATION) in vec2 LIBRARY_UV1_NAME;
#define libraryUv1In LIBRARY_UV1_NAME
#endif
#else
const vec2 libraryUv1In = vec2(0.0);
#endif
#if LIBRARY_UV2
#if PULLED
layout(std430) readonly buffer RawPoolUV2 { float d[]; } poolUV2;
vec2 libraryUv2In;
#else
layout(location = LIBRARY_UV2_LOCATION) in vec2 LIBRARY_UV2_NAME;
#define libraryUv2In LIBRARY_UV2_NAME
#endif
#else
const vec2 libraryUv2In = vec2(0.0);
#endif
#if LIBRARY_TANGENT
#if PULLED
layout(std430) readonly buffer RawPoolTANGENT { float d[]; } poolTANGENT;
vec4 libraryTangentIn;
#else
layout(location = LIBRARY_TANGENT_LOCATION) in vec4 LIBRARY_TANGENT_NAME;
#define libraryTangentIn LIBRARY_TANGENT_NAME
#endif
#endif
layout(location = 4) out vec4 libraryInUv;
layout(location = 5) out vec4 libraryInData;
layout(location = 6) out vec4 libraryInWorld;
layout(location = 7) out vec4 libraryInNormal;
layout(location = 8) out vec4 libraryInTangent;
#if PULLED
layout(location = 9) flat out uvec4 pulledMaterial;
layout(location = 10) flat out vec4 pulledObjectColour;
#endif

// A zero vector stays usable: the unit diagonal stands in for it.
vec3 surfaceUnit(vec3 v) {
  float l2 = dot(v, v);
  return l2 > 0.0 ? v * inversesqrt(l2) : vec3(0.57735026);
}

// Passes what the surface reads of the vertex [v] (a pulled form's index in
// the pools) at the world position [w] with the world normal [n].
void librarySurfaceVertex(uint v, vec3 w, vec3 n) {
#if PULLED
  libraryUv0In = vec2(poolUV0.d[v * 2u], poolUV0.d[v * 2u + 1u]);
#if LIBRARY_UV1
  libraryUv1In = vec2(poolUV1.d[v * 2u], poolUV1.d[v * 2u + 1u]);
#endif
#if LIBRARY_UV2
  libraryUv2In = vec2(poolUV2.d[v * 2u], poolUV2.d[v * 2u + 1u]);
#endif
#if LIBRARY_TANGENT
  libraryTangentIn = vec4(poolTANGENT.d[v * 4u], poolTANGENT.d[v * 4u + 1u], poolTANGENT.d[v * 4u + 2u],
                          poolTANGENT.d[v * 4u + 3u]);
#endif
  pulledMaterial = uvec4(Instance.materialBase / 4u, Instance.materialTextures / 4u, 0u, libraryBase);
  pulledObjectColour = vec4(Object.sObjectDiffuseColor, Object.sObjectAlpha);
#endif
  libraryInUv = libraryUv(libraryUv0In, libraryUv1In, libraryUv2In, libraryColor);
#if LIBRARY_DATA
  libraryInData = libraryUv1(libraryUv0In, libraryUv1In, libraryUv2In, libraryColor);
#else
  libraryInData = vec4(0.0);
#endif
  libraryInWorld = vec4(w, 0.0);
  libraryInNormal = vec4(n, 0.0);
#if LIBRARY_TANGENT && SKINNED
  // The frame's skinning gives the tangent in the world.
  libraryInTangent = libraryTangentIn;
#elif LIBRARY_TANGENT
  vec3 t = libraryTangentIn.xyz;
  libraryInTangent = vec4(surfaceUnit(vec3(onRow(t, Object.sWorldMatrix[0]), onRow(t, Object.sWorldMatrix[1]),
                                         onRow(t, Object.sWorldMatrix[2]))),
                        libraryTangentIn.w);
#else
  libraryInTangent = vec4(surfaceUnit(vec3(Object.sWorldMatrix[0].z, Object.sWorldMatrix[1].z, Object.sWorldMatrix[2].z)),
                        1.0);
#endif
}
#endif
