#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The vertex stage of SceneShadowMap of Minecraft2.exe for a material whose
// position reads none of its values. A skinned mesh has its world position
// from the frame's skinning. A local light's map clips by the camera's four
// planes. A cascade places the vertex in its tile of the atlas by the
// cascade's rows and clips to the tile, or by the camera's planes with
// CLIP_PLANES. The engine lacks Direct3D's depth clamp. A cascade keeps its
// triangles from the clip at the near and far planes here and gives the
// pixel stage its depth to clamp (formats/s2/lighting.md "The key light's
// cascades"). PULLED is the form of a pulled pass, which reads the vertex,
// the rows and the cascade of its cluster. An episode's cook writes the
// library forms of a material that moves its vertices, whose position is
// its vertex function's (bodies/depth_library.glsl).
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"

// static SKINNED
// static PULLED
layout(constant_id = 0) const float CASCADE = 0.0;
layout(constant_id = 1) const float CLIP_PLANES = 0.0;

uniform textureBuffer sBufferShadowCascades;

#if PULLED
#include "bodies/pulled.glsl"
#if SKINNED
// The frame's skinning output, its words per vertex in the instance's flags.
layout(std430) readonly buffer RawSkinOut { uint d[]; } skinOut;
vec3 vsi0_TEXCOORD7;
#else
layout(std430) readonly buffer RawPoolPOSITION { float d[]; } poolPOSITION;
vec4 vsi0_POSITION0;
#endif
#else
#if !SKINNED
#include "bodies/buffer_object.glsl"
#include "bodies/buffer_instance.glsl"
#endif
#include "bodies/buffer_mesh_batch.glsl"
uniform utextureBuffer sBufferStartInstance;
#if SKINNED
layout(location = 0) in vec3 vsi0_TEXCOORD7;
#else
layout(location = 0) in vec4 vsi0_POSITION0;
#endif
#endif

#ifdef MESH_LIBRARY
#include "bodies/standard_block.glsl"
#include "bodies/depth_library.glsl"
#endif

invariant gl_Position;
layout(location = 15) noperspective out float depth;

vec3 world() {
#if SKINNED
#ifdef MESH_LIBRARY
#if LIBRARY_NORMAL
  return libraryWorldSkinned(vsi0_TEXCOORD7, libraryNormal, libraryColor, vsi0_TEXCOORD7);
#else
  return libraryWorldSkinned(vsi0_TEXCOORD7, vec3(0.0), libraryColor, vsi0_TEXCOORD7);
#endif
#else
  return vsi0_TEXCOORD7;
#endif
#else
  vec4 p = vsi0_POSITION0;
  vec3 local = vec3(fma(p.x, Instance.sMeshPositionScale.x, p.w * Instance.sMeshPositionWScale.x),
                    fma(p.y, Instance.sMeshPositionScale.y, p.w * Instance.sMeshPositionWScale.y),
                    fma(p.z, Instance.sMeshPositionScale.z, p.w * Instance.sMeshPositionWScale.z)) +
               Instance.sMeshPositionOffset;
  vec3 w;
  for (int r = 0; r < 3; r++) {
    vec4 m = Object.sWorldMatrix[r];
    w[r] = fma(local.z, m.z, fma(local.y, m.y, local.x * m.x)) + m.w;
  }
#ifdef MESH_LIBRARY
#if LIBRARY_NORMAL
  w = libraryWorld(p, libraryNormal, libraryColor, w);
#else
  w = libraryWorld(p, vec3(0.0), libraryColor, w);
#endif
#endif
  return w;
#endif
}

// A plane or a matrix row over the world position, in the shipped shaders'
// order of terms.
float onRow(vec3 w, vec4 r) {
  return fma(1.0, r.w, fma(w.z, r.z, fma(w.y, r.y, w.x * r.x)));
}

#if PULLED
void pull() {
  uint idx = pullVertex();
  uint v = Instance.baseVertex + idx;
#if SKINNED
  uint at = Instance.skinOutput + idx * ((Instance.flags >> 8u) & 0xffu);
  vsi0_TEXCOORD7 = uintBitsToFloat(uvec3(skinOut.d[at], skinOut.d[at + 1u], skinOut.d[at + 2u]));
#else
  vsi0_POSITION0 = vec4(poolPOSITION.d[v * 3u], poolPOSITION.d[v * 3u + 1u], poolPOSITION.d[v * 3u + 2u], 1.0);
#endif
#ifdef MESH_LIBRARY
  libraryLoad(v);
#endif
}

uint cascadeOf() {
  return pulledCascade;
}
#else
uint cascadeOf() {
  return texelFetch(sBufferStartInstance, int(MeshBatch.sMeshBatchIndex)).x + uint(gl_InstanceIndex - gl_BaseInstance);
}
#endif

void main() {
#if PULLED
  pull();
#else
#ifdef MESH_LIBRARY
  libraryLoad(0u);
#endif
#endif
  vec3 w = world();
  vec4 planes = vec4(onRow(w, Camera.sCameraClipPlanes[0]), onRow(w, Camera.sCameraClipPlanes[1]),
                     onRow(w, Camera.sCameraClipPlanes[2]), onRow(w, Camera.sCameraClipPlanes[3]));
  vec4 clip = vec4(1.0);
  vec4 position;
  if (FEATURE(CASCADE)) {
    uint cascade = cascadeOf();
    int rows = int(cascade) * 13;
    float x = onRow(w, texelFetch(sBufferShadowCascades, rows + 1));
    float y = onRow(w, texelFetch(sBufferShadowCascades, rows + 2));
    float z = onRow(w, texelFetch(sBufferShadowCascades, rows + 3));
    // The cascade's quarter of the atlas, from its tile's x in [0, 1].
    float tile = fma(fma(fma(x, 0.5, 0.5), 0.25, float(cascade) * 0.25), 2.0, -1.0);
    position = vec4(tile, y, z, 1.0);
    clip = FEATURE(CLIP_PLANES) ? planes : fma(vec4(1.0), vec4(1.0), vec4(x, x, y, y) * vec4(1.0, -1.0, 1.0, -1.0));
  } else {
    position = fma(vec4(w.z), Camera.sViewProjectionMatrix[2],
                   fma(vec4(w.x), Camera.sViewProjectionMatrix[0], w.y * Camera.sViewProjectionMatrix[1])) +
               Camera.sViewProjectionMatrix[3];
    if (FEATURE(CLIP_PLANES)) clip = planes;
  }
  gl_ClipDistance[0] = clip.x;
  gl_ClipDistance[1] = clip.y;
  gl_ClipDistance[2] = clip.z;
  gl_ClipDistance[3] = clip.w;
  gl_Position = position;
  depth = gl_Position.z / gl_Position.w;
  if (FEATURE(CASCADE)) gl_Position.z = clamp(gl_Position.z, 0.0, gl_Position.w);
}
