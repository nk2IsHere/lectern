#version 460 core
// The vertex stage of ScenePreZ of Minecraft2.exe for a material whose
// pre-Z programs read none of its values, the position alone. The main pass
// tests depth against this pass, which needs the main pass's position to the
// bit. A skinned mesh has its world position from the frame's skinning.
// ALPHA passes the standard block's alpha test to the pixel stage, the base
// texture's coordinates through the instance's and the material's
// transforms and the opacity, the cutoff and the block's field bits. An
// episode's cook writes the library forms of a material that moves its
// vertices, whose position is its vertex function's
// (bodies/depth_library.glsl), and those of a custom surface that tests the
// alpha (bodies/depth_surface_vertex.glsl).
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"

// static SKINNED
// static ALPHA

// The pass draws no pulled form.
#define PULLED 0

#if !SKINNED
#include "bodies/buffer_object.glsl"
#else
#ifdef LIBRARY_SURFACE
#include "bodies/buffer_object.glsl"
#endif
#endif
#if !SKINNED || ALPHA
#include "bodies/buffer_instance.glsl"
#else
#ifdef LIBRARY_SURFACE
#include "bodies/buffer_instance.glsl"
#endif
#endif
#if SKINNED
layout(location = 0) in vec3 vsi0_TEXCOORD7;
#else
layout(location = 0) in vec4 vsi0_POSITION0;
#endif
#if ALPHA
layout(location = 1) in vec2 vsi1_TEXCOORD0;
#include "bodies/standard_block.glsl"
layout(location = 0) out vec2 alphaUv;
layout(location = 1) flat out vec4 alphaValues;
#endif

#ifdef MESH_LIBRARY
#if !ALPHA
#include "bodies/standard_block.glsl"
#endif
#include "bodies/depth_library.glsl"
#endif

invariant gl_Position;

// A matrix row of three columns over v, in the shipped shaders' order of
// terms.
float onRow(vec3 v, vec4 r) {
  return fma(v.z, r.z, fma(v.y, r.y, v.x * r.x));
}

#ifdef MESH_LIBRARY
#include "bodies/depth_surface_vertex.glsl"
#endif

void main() {
#ifdef MESH_LIBRARY
  libraryLoad(0u);
#endif
#if SKINNED
  vec3 w = vsi0_TEXCOORD7;
#ifdef MESH_LIBRARY
#if LIBRARY_NORMAL
  w = libraryWorldSkinned(w, libraryNormal, libraryColor, w);
#else
  w = libraryWorldSkinned(w, vec3(0.0), libraryColor, w);
#endif
#endif
#else
  vec4 p = vsi0_POSITION0;
  vec3 local = vec3(fma(p.x, Instance.sMeshPositionScale.x, p.w * Instance.sMeshPositionWScale.x),
                    fma(p.y, Instance.sMeshPositionScale.y, p.w * Instance.sMeshPositionWScale.y),
                    fma(p.z, Instance.sMeshPositionScale.z, p.w * Instance.sMeshPositionWScale.z)) +
               Instance.sMeshPositionOffset;
  vec3 w = vec3(onRow(local, Object.sWorldMatrix[0]) + Object.sWorldMatrix[0].w,
                onRow(local, Object.sWorldMatrix[1]) + Object.sWorldMatrix[1].w,
                onRow(local, Object.sWorldMatrix[2]) + Object.sWorldMatrix[2].w);
#ifdef MESH_LIBRARY
#if LIBRARY_NORMAL
  w = libraryWorld(p, libraryNormal, libraryColor, w);
#else
  w = libraryWorld(p, vec3(0.0), libraryColor, w);
#endif
#endif
#endif
#ifdef LIBRARY_SURFACE
  vec3 n = libraryNormal;
#if SKINNED
  librarySurfaceVertex(0u, w, surfaceUnit(n));
#else
  librarySurfaceVertex(0u, w, surfaceUnit(vec3(onRow(n, Object.sWorldMatrix[0]), onRow(n, Object.sWorldMatrix[1]),
                                               onRow(n, Object.sWorldMatrix[2]))));
#endif
#endif
#if ALPHA
  vec2 uv = fma(vsi1_TEXCOORD0, Instance.sTexCoordTransform0.zw, Instance.sTexCoordTransform0.xy);
  alphaUv = standardUv(STANDARD_FIELD_BASE, uv);
  alphaValues = vec4(Standard.baseColor.w, Standard.scalars.x, uintBitsToFloat(Standard.bits.x), 0.0);
#endif
  gl_Position = fma(vec4(w.z), Camera.sViewProjectionMatrix[2],
                    fma(vec4(w.x), Camera.sViewProjectionMatrix[0], w.y * Camera.sViewProjectionMatrix[1])) +
                Camera.sViewProjectionMatrix[3];
}
