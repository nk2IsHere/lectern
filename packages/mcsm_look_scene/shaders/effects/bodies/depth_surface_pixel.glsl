// The pixel stage's part of a depth library form whose entries' custom
// surfaces test the alpha (LIBRARY_SURFACE, depth_surface_vertex.glsl):
// the entry's surface over the library's texture inputs, whose discard is
// the pass's alpha test. The surface reads the interpolated normal as its
// normal. The cook defines LIBRARY_ROWS for the rows of the entries'
// blocks and LIBRARY_SCENE for the scene's block and puts the episode's
// library in place of bodies/library.glsl. A pulled form gives the surface
// the object's colour and alpha.
#ifdef LIBRARY_SURFACE
layout(location = 4) in vec4 libraryInUv;
layout(location = 5) in vec4 libraryInData;
layout(location = 6) in vec4 libraryInWorld;
layout(location = 7) in vec4 libraryInNormal;
layout(location = 8) in vec4 libraryInTangent;
#include "bodies/buffer_camera.glsl"
#if LIBRARY_SCENE
#include "bodies/buffer_scene.glsl"
#endif
#if PULLED
// The members of the object that a surface reads, which the stage cannot
// read from the rows.
struct PulledObjectView {
  vec3 sObjectDiffuseColor;
  float sObjectAlpha;
};
PulledObjectView Object;
layout(location = 9) flat in uvec4 pulledMaterial;
layout(location = 10) flat in vec4 pulledObjectColour;
#else
#include "bodies/buffer_object.glsl"
#endif
#include "bodies/standard_block.glsl"
uint libraryBase = 0u;
uint libraryEntry;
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
// The depth passes write no colour.
#define LIBRARY_LOBE false
#include "bodies/library.glsl"

// Runs the entry's surface, which discards the pixels that fail the alpha
// test, and returns its alpha.
float librarySurfaceAlpha() {
#if PULLED
  loadStandard(pulledMaterial.x);
  libraryBase = pulledMaterial.w;
  Object.sObjectDiffuseColor = pulledObjectColour.xyz;
  Object.sObjectAlpha = pulledObjectColour.w;
#endif
  libraryEntry = Standard.bits.z >> 16u;
  SurfaceIn s;
  s.uv0 = libraryInUv.xy;
  s.uv1 = libraryInUv.zw;
  s.position = libraryInWorld.xyz;
  s.vertexNormal = libraryInNormal.xyz;
  s.tangent = libraryInTangent;
  s.color = vec4(0.0);
  s.vertexData = libraryInData;
  s.normal = libraryInNormal.xyz;
  s.sphere = vec2(0.0);
  SurfaceOut o;
  o.alpha = 1.0;
  o.glow = 0.0;
  o.emissive = vec3(0.0);
  o.albedo = vec3(0.0);
  o.specular = vec3(0.0);
  o.gloss = 0.0;
  o.glowAlpha = 0.0;
  surface(s, o);
  return o.alpha;
}
#endif
