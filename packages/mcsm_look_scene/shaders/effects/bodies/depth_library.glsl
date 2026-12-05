// The library of a depth effect's library form, an episode's cook's form of
// the effect with its materials' vertex functions (MESH_LIBRARY). The cook
// defines LIBRARY_COLOR with LIBRARY_COLOR_LOCATION and LIBRARY_COLOR_NAME
// for the vertex colour, LIBRARY_NORMAL with LIBRARY_NORMAL_LOCATION and
// LIBRARY_NORMAL_NAME for a normal that the stage does not read itself,
// LIBRARY_SCENE for the scene's block and LIBRARY_ROWS for the rows of the
// entry's block. The standard block's draw word holds the entry's index
// from bit 16.
#ifdef MESH_LIBRARY
#if LIBRARY_SCENE
#include "bodies/buffer_scene.glsl"
#endif
#if LIBRARY_COLOR
#if PULLED
layout(std430) readonly buffer RawPoolCOLOR0 { uint d[]; } poolCOLOR0;
vec4 libraryColor;
#else
layout(location = LIBRARY_COLOR_LOCATION) in vec4 LIBRARY_COLOR_NAME;
#define libraryColor LIBRARY_COLOR_NAME
#endif
#else
const vec4 libraryColor = vec4(0.0);
#endif
#if LIBRARY_NORMAL
#if PULLED
layout(std430) readonly buffer RawPoolNORMAL { float d[]; } poolNORMAL;
vec3 libraryNormal;
#else
layout(location = LIBRARY_NORMAL_LOCATION) in vec3 LIBRARY_NORMAL_NAME;
#define libraryNormal LIBRARY_NORMAL_NAME
#endif
#endif
uint libraryBase = 0u;
uint libraryEntry;
uint libraryVertex = 0u;
#if LIBRARY_ROWS > 0
#if PULLED
uvec4 libraryRow(uint i) {
  return pulledMaterials.data[i];
}
#else
uniform BufferMaterialMain { uvec4 data[LIBRARY_ROWS]; } Library;
uvec4 libraryRow(uint i) {
  return Library.data[i];
}
#endif
#endif
#include "bodies/library.glsl"

// Reads the entry and its rows of the draw. A pulled form reads the
// vertex's colour and normal from the pools at vertex [v].
void libraryLoad(uint v) {
  libraryVertex = v;
#if PULLED
  loadStandard(Instance.materialBase / 4u);
  libraryBase = Instance.materialMain / 4u;
#if LIBRARY_COLOR
  libraryColor = unpackUnorm4x8(poolCOLOR0.d[v]);
#endif
#if LIBRARY_NORMAL
  libraryNormal = vec3(poolNORMAL.d[v * 3u], poolNORMAL.d[v * 3u + 1u], poolNORMAL.d[v * 3u + 2u]);
#endif
#endif
  libraryEntry = Standard.bits.z >> 16u;
}
#endif
