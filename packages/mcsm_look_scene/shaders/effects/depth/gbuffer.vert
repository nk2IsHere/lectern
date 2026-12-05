#version 460 core
// The vertex stage of SceneGBuffer of Minecraft2.exe for a material whose
// G-buffer programs read none of its values. The G-buffer's texel holds the
// view's normal in the exe's spheremap form and the motion since the last
// frame. OUTPUT_DEPTH adds the linear depth. The main pass tests depth for
// equality with this pass, which needs the main pass's position to the bit.
// A skinned mesh has its world position and normal from the frame's
// skinning. PULLED is the form of a pulled pass. ALPHA passes the
// standard block's alpha test to the pixel stage. It passes the base
// texture's coordinates, TEXCOORD0 through the instance's and the material's
// transforms as the exe's G-buffer stages take them, and the opacity, the
// cutoff, the block's field bits and the base texture's layer of a pulled
// draw. An episode's cook writes the library forms of a material that moves
// its vertices, whose position is its vertex function's
// (bodies/depth_library.glsl), and those of a custom surface that tests the
// alpha, which passes what the surface reads (bodies/depth_surface_vertex.glsl).
// The normal and the motion's last position are the shipped stages', from
// the mesh's normal and the moved position.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"

// static SKINNED
// static OUTPUT_DEPTH
// static PULLED
// static ALPHA

#if PULLED
#include "bodies/pulled.glsl"
#if ALPHA
layout(std430) readonly buffer RawPoolUV0 { float d[]; } poolUV0;
vec2 vsi2_TEXCOORD0;
#endif
#if SKINNED
// The frame's skinning output, its words per vertex and its normals in the
// instance's flags. An output without normals leaves the mesh's own.
layout(std430) readonly buffer RawSkinOut { uint d[]; } skinOut;
layout(std430) readonly buffer RawPoolNORMAL { float d[]; } poolNORMAL;
vec3 vsi0_TEXCOORD7;
vec3 vsi1_NORMAL0;
#else
layout(std430) readonly buffer RawPoolPOSITION { float d[]; } poolPOSITION;
layout(std430) readonly buffer RawPoolNORMAL { float d[]; } poolNORMAL;
vec4 vsi0_POSITION0;
vec3 vsi1_NORMAL0;
#endif
#else
#include "bodies/buffer_object.glsl"
#if !SKINNED || ALPHA
#include "bodies/buffer_instance.glsl"
#endif
#if SKINNED
layout(location = 0) in vec3 vsi0_TEXCOORD7;
#else
layout(location = 0) in vec4 vsi0_POSITION0;
#endif
layout(location = 1) in vec3 vsi1_NORMAL0;
#if ALPHA
layout(location = 2) in vec2 vsi2_TEXCOORD0;
#endif
#endif
#if ALPHA
#include "bodies/standard_block.glsl"
layout(location = 2) out vec2 alphaUv;
layout(location = 3) flat out vec4 alphaValues;
#endif
#ifdef MESH_LIBRARY
#if !ALPHA
#include "bodies/standard_block.glsl"
#endif
#include "bodies/depth_library.glsl"
#endif

invariant gl_Position;
layout(location = 0) out vec4 normalMotion;
#if OUTPUT_DEPTH
layout(location = 1) out vec4 linearDepth;
#endif

#if PULLED
void pull() {
  uint idx = pullVertex();
  uint v = Instance.baseVertex + idx;
  vec3 normal = vec3(poolNORMAL.d[v * 3u], poolNORMAL.d[v * 3u + 1u], poolNORMAL.d[v * 3u + 2u]);
#if SKINNED
  uint at = Instance.skinOutput + idx * ((Instance.flags >> 8u) & 0xffu);
  uint normals = (Instance.flags >> 16u) & 0xfu;
  vsi0_TEXCOORD7 = uintBitsToFloat(uvec3(skinOut.d[at], skinOut.d[at + 1u], skinOut.d[at + 2u]));
  vsi1_NORMAL0 = (normals >= 1u ? unpackSnorm4x8(skinOut.d[at + 3u]) : vec4(normal, 1.0)).xyz;
#else
  vsi0_POSITION0 = vec4(poolPOSITION.d[v * 3u], poolPOSITION.d[v * 3u + 1u], poolPOSITION.d[v * 3u + 2u], 1.0);
  vsi1_NORMAL0 = normal;
#endif
#if ALPHA
  vsi2_TEXCOORD0 = vec2(poolUV0.d[v * 2u], poolUV0.d[v * 2u + 1u]);
#endif
#ifdef MESH_LIBRARY
  libraryLoad(v);
#endif
}
#endif

// A matrix row of three columns over v, in the shipped shaders' order of
// terms.
float onRow(vec3 v, vec4 r) {
  return fma(v.z, r.z, fma(v.y, r.y, v.x * r.x));
}

// A column of the camera's matrices over v as the shipped shaders sum it.
float onColumn(vec3 v, mat4 m, int c) {
  return fma(v.z, m[2][c], fma(v.x, m[0][c], v.y * m[1][c])) + m[3][c];
}

#ifdef MESH_LIBRARY
#include "bodies/depth_surface_vertex.glsl"
#endif

void main() {
#if PULLED
  pull();
#else
#ifdef MESH_LIBRARY
  libraryLoad(0u);
#endif
#endif
#if SKINNED
  vec3 w = vsi0_TEXCOORD7;
  vec3 n = vsi1_NORMAL0;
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
  w = libraryWorld(p, vsi1_NORMAL0, libraryColor, w);
#endif
  vec3 m = vec3(onRow(vsi1_NORMAL0, Object.sWorldMatrix[0]), onRow(vsi1_NORMAL0, Object.sWorldMatrix[1]),
                onRow(vsi1_NORMAL0, Object.sWorldMatrix[2]));
  float m2 = fma(m.z, m.z, fma(m.y, m.y, m.x * m.x));
  float im = inversesqrt(m2);
  vec3 n = 0.0 < m2 ? m * im : vec3(0.5773500204086304);
#endif
#ifdef LIBRARY_SURFACE
  librarySurfaceVertex(libraryVertex, w, n);
#endif
  // The normal in the view, encoded as the exe's G-buffer holds it.
  vec3 view = vec3(fma(n.z, Camera.sViewMatrix[2].x, fma(n.x, Camera.sViewMatrix[0].x, n.y * Camera.sViewMatrix[1].x)),
                   fma(n.z, Camera.sViewMatrix[2].y, fma(n.x, Camera.sViewMatrix[0].y, n.y * Camera.sViewMatrix[1].y)),
                   fma(n.z, Camera.sViewMatrix[2].z, fma(n.x, Camera.sViewMatrix[0].z, n.y * Camera.sViewMatrix[1].z)));
  float iv = inversesqrt(fma(view.z, view.z, fma(view.y, view.y, view.x * view.x)));
  float e = sqrt(fma(iv * view.z, 8.0, 8.0));
  vec3 prev = vec3(onRow(w, Object.sPrevWorldMatrix[0]) + Object.sPrevWorldMatrix[0].w,
                   onRow(w, Object.sPrevWorldMatrix[1]) + Object.sPrevWorldMatrix[1].w,
                   onRow(w, Object.sPrevWorldMatrix[2]) + Object.sPrevWorldMatrix[2].w);
  float pw = onColumn(prev, Camera.sPrevViewProjectionMatrix, 3);
  float cw = onColumn(w, Camera.sViewProjectionMatrix, 3);
  vec2 motion = vec2(-(onColumn(prev, Camera.sPrevViewProjectionMatrix, 0) / pw) + onColumn(w, Camera.sViewProjectionMatrix, 0) / cw,
                     -(onColumn(prev, Camera.sPrevViewProjectionMatrix, 1) / pw) + onColumn(w, Camera.sViewProjectionMatrix, 1) / cw);
  normalMotion = vec4((iv * view.x) / e + 0.5, (iv * view.y) / e + 0.5, fma(motion.x, 0.25, 0.5), fma(motion.y, 0.25, 0.5));
#if ALPHA
#if PULLED
  // The rows' offsets are in words, the material table's rows four words.
  loadStandard(Instance.materialBase / 4u);
  float layer = float(pulledMaterials.data[Instance.materialTextures / 4u].x);
#else
  float layer = 0.0;
#endif
  vec2 uv = fma(vsi2_TEXCOORD0, Instance.sTexCoordTransform0.zw, Instance.sTexCoordTransform0.xy);
  alphaUv = standardUv(STANDARD_FIELD_BASE, uv);
  alphaValues = vec4(Standard.baseColor.w, Standard.scalars.x, uintBitsToFloat(Standard.bits.x), layer);
#endif
#if OUTPUT_DEPTH
  float z = fma(1.0, Camera.sTransposeViewZ.w,
                fma(w.z, Camera.sTransposeViewZ.z, fma(w.y, Camera.sTransposeViewZ.y, w.x * Camera.sTransposeViewZ.x)));
  linearDepth = vec4(0.0, 0.0, 0.0, min((1.0 / Camera.sCameraFar) * -z, 1.0));
#endif
  gl_Position = fma(vec4(w.z), Camera.sViewProjectionMatrix[2],
                    fma(vec4(w.x), Camera.sViewProjectionMatrix[0], w.y * Camera.sViewProjectionMatrix[1])) +
                Camera.sViewProjectionMatrix[3];
}
