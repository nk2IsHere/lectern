#version 460 core
// The vertex stage of Mesh of Minecraft2.exe for a material that the
// standard surface draws. It places the vertex in the world and on the
// screen, passes the normal, the tangent, the coordinates of the texture
// fields, the lightmap's and Enlighten's coordinates and the linear depth,
// and with Enlighten the ambient light of the normal and of the reflection
// per vertex. The two coordinate slots hold the coordinates of the fields
// that the standard block puts in them, each through its UV set's instance
// transform and the field's transform in the exe's order of terms.
// TANGENT, UV1, LIGHTMAP and ENLIGHTEN declare the mesh's streams that a
// form reads. A mesh without tangents takes the object's z axis.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"

// static SKINNED
// static PULLED
// static TANGENT
// static UV1
// static LIGHTMAP
// static ENLIGHTEN
// static CIN_LIGHTING

layout(constant_id = 1) const float SHADING = 0.0; // values 0 1 2 3 4

// A form declares only the blocks that it reads: the Vulkan form of an
// unread block takes a binding that the draw does not bind.
#if ENLIGHTEN
#include "bodies/buffer_light_env.glsl"
#include "bodies/buffer_light_ambient.glsl"
#if CIN_LIGHTING
#include "bodies/buffer_light_cin.glsl"
#endif
#endif

#if PULLED
#include "bodies/pulled.glsl"
#if SKINNED
// The frame's skinning output, its words per vertex and its normals in the
// instance's flags. An output without normals leaves the mesh's own.
layout(std430) readonly buffer RawSkinOut { uint d[]; } skinOut;
#else
layout(std430) readonly buffer RawPoolPOSITION { float d[]; } poolPOSITION;
#endif
layout(std430) readonly buffer RawPoolNORMAL { float d[]; } poolNORMAL;
#if TANGENT
layout(std430) readonly buffer RawPoolTANGENT { float d[]; } poolTANGENT;
#endif
layout(std430) readonly buffer RawPoolUV0 { float d[]; } poolUV0;
#if UV1
layout(std430) readonly buffer RawPoolUV1 { float d[]; } poolUV1;
#endif
#if ENLIGHTEN
layout(std430) readonly buffer RawPoolUV4 { float d[]; } poolUV4;
#endif
#if LIGHTMAP
layout(std430) readonly buffer RawPoolUV5 { float d[]; } poolUV5;
#endif
vec3 inWorld;
vec4 inPosition;
vec3 inNormal;
vec4 inTangent;
vec2 inUv0;
vec2 inUv1;
vec2 inEnlightenUv;
vec2 inLightmapUv;
#else
#if !SKINNED || !TANGENT || ENLIGHTEN
#include "bodies/buffer_object.glsl"
#endif
#include "bodies/buffer_instance.glsl"
// The inputs' locations follow each other: a gap fails impellerc's
// reflection. An input's name is its location and semantic.
#if SKINNED
layout(location = 0) in vec3 vsi0_TEXCOORD7;
#define inWorld vsi0_TEXCOORD7
vec4 inPosition;
#else
layout(location = 0) in vec4 vsi0_POSITION0;
#define inPosition vsi0_POSITION0
vec3 inWorld;
#endif
layout(location = 1) in vec3 vsi1_NORMAL0;
#define inNormal vsi1_NORMAL0
#if TANGENT
layout(location = 2) in vec4 vsi2_TANGENT0;
#define inTangent vsi2_TANGENT0
#else
vec4 inTangent;
#endif
#if TANGENT
layout(location = 3) in vec2 vsi3_TEXCOORD0;
#define inUv0 vsi3_TEXCOORD0
#else
layout(location = 2) in vec2 vsi2_TEXCOORD0;
#define inUv0 vsi2_TEXCOORD0
#endif
#if UV1
#if TANGENT
layout(location = 4) in vec2 vsi4_TEXCOORD1;
#define inUv1 vsi4_TEXCOORD1
#else
layout(location = 3) in vec2 vsi3_TEXCOORD1;
#define inUv1 vsi3_TEXCOORD1
#endif
#else
vec2 inUv1;
#endif
#if ENLIGHTEN
#if TANGENT == 1 && UV1 == 1
layout(location = 5) in vec2 vsi5_TEXCOORD4;
#define inEnlightenUv vsi5_TEXCOORD4
#elif TANGENT == 1 && UV1 == 0
layout(location = 4) in vec2 vsi4_TEXCOORD4;
#define inEnlightenUv vsi4_TEXCOORD4
#elif TANGENT == 0 && UV1 == 1
layout(location = 4) in vec2 vsi4_TEXCOORD4;
#define inEnlightenUv vsi4_TEXCOORD4
#elif TANGENT == 0 && UV1 == 0
layout(location = 3) in vec2 vsi3_TEXCOORD4;
#define inEnlightenUv vsi3_TEXCOORD4
#endif
#else
vec2 inEnlightenUv;
#endif
#if LIGHTMAP
#if TANGENT + UV1 + ENLIGHTEN == 3
layout(location = 6) in vec2 vsi6_TEXCOORD5;
#define inLightmapUv vsi6_TEXCOORD5
#elif TANGENT + UV1 + ENLIGHTEN == 2
layout(location = 5) in vec2 vsi5_TEXCOORD5;
#define inLightmapUv vsi5_TEXCOORD5
#elif TANGENT + UV1 + ENLIGHTEN == 1
layout(location = 4) in vec2 vsi4_TEXCOORD5;
#define inLightmapUv vsi4_TEXCOORD5
#elif TANGENT + UV1 + ENLIGHTEN == 0
layout(location = 3) in vec2 vsi3_TEXCOORD5;
#define inLightmapUv vsi3_TEXCOORD5
#endif
#else
vec2 inLightmapUv;
#endif
#endif
#include "bodies/standard_block.glsl"

// MESH_LIBRARY is a library form of an episode's cook. The cook defines
// LIBRARY_SURFACE for the coordinates of the entry's UV functions,
// LIBRARY_DATA for its second UV function as TEXCOORD1, LIBRARY_ANIMATED
// for the world position of its vertex function, LIBRARY_COLOR with
// LIBRARY_COLOR_LOCATION and LIBRARY_COLOR_NAME for the vertex colour,
// LIBRARY_UV2 with LIBRARY_UV2_LOCATION and LIBRARY_UV2_NAME for the third
// UV set, LIBRARY_SCENE for the scene's block and LIBRARY_ROWS for the rows
// of the entry's block.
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
#if LIBRARY_UV2
#if PULLED
layout(std430) readonly buffer RawPoolUV2 { float d[]; } poolUV2;
vec2 libraryUv2;
#else
layout(location = LIBRARY_UV2_LOCATION) in vec2 LIBRARY_UV2_NAME;
#define libraryUv2 LIBRARY_UV2_NAME
#endif
#else
const vec2 libraryUv2 = vec2(0.0);
#endif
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
#include "bodies/library.glsl"
#endif

invariant gl_Position;
layout(location = 0) out vec4 uv; // TEXCOORD0
#if LIGHTMAP || ENLIGHTEN
layout(location = 1) out vec4 lightUv; // TEXCOORD2
#endif
layout(location = 2) out vec4 tangent; // TEXCOORD3
layout(location = 3) out vec4 depth; // TEXCOORD4
layout(location = 4) out vec4 normalOut; // TEXCOORD5
layout(location = 5) out vec4 world; // TEXCOORD6
#if ENLIGHTEN
layout(location = 6) out vec4 ambientLight; // COLOR0
layout(location = 7) out vec4 ambientSpecular; // COLOR1
#endif
#if PULLED
// The rows of the standard block and of the layers, and the members of the
// object that the pixel stage reads, which cannot read the rows.
layout(location = 8) flat out uvec4 pulledMaterial;
layout(location = 9) flat out vec4 pulledObjectColour;
layout(location = 10) flat out vec4 pulledObjectReflection;
#endif
#ifdef MESH_LIBRARY
#if LIBRARY_DATA
layout(location = 11) out vec4 vertexData; // TEXCOORD1
#endif
#endif

#if PULLED
void pull() {
  uint idx = pullVertex();
  uint v = Instance.baseVertex + idx;
  vec3 normal = vec3(poolNORMAL.d[v * 3u], poolNORMAL.d[v * 3u + 1u], poolNORMAL.d[v * 3u + 2u]);
#if TANGENT
  vec4 t = vec4(poolTANGENT.d[v * 4u], poolTANGENT.d[v * 4u + 1u], poolTANGENT.d[v * 4u + 2u], poolTANGENT.d[v * 4u + 3u]);
#endif
#if SKINNED
  uint at = Instance.skinOutput + idx * ((Instance.flags >> 8u) & 0xffu);
  uint normals = (Instance.flags >> 16u) & 0xfu;
  inWorld = uintBitsToFloat(uvec3(skinOut.d[at], skinOut.d[at + 1u], skinOut.d[at + 2u]));
  inNormal = (normals >= 1u ? unpackSnorm4x8(skinOut.d[at + 3u]) : vec4(normal, 1.0)).xyz;
#if TANGENT
  inTangent = normals >= 2u ? unpackSnorm4x8(skinOut.d[at + 4u]) : t;
#endif
#else
  inPosition = vec4(poolPOSITION.d[v * 3u], poolPOSITION.d[v * 3u + 1u], poolPOSITION.d[v * 3u + 2u], 1.0);
  inNormal = normal;
#if TANGENT
  inTangent = t;
#endif
#endif
  inUv0 = vec2(poolUV0.d[v * 2u], poolUV0.d[v * 2u + 1u]);
#if UV1
  inUv1 = vec2(poolUV1.d[v * 2u], poolUV1.d[v * 2u + 1u]);
#endif
#if ENLIGHTEN
  inEnlightenUv = vec2(poolUV4.d[v * 2u], poolUV4.d[v * 2u + 1u]);
#endif
#if LIGHTMAP
  inLightmapUv = vec2(poolUV5.d[v * 2u], poolUV5.d[v * 2u + 1u]);
#endif
#ifdef MESH_LIBRARY
#if LIBRARY_COLOR
  libraryColor = unpackUnorm4x8(poolCOLOR0.d[v]);
#endif
#if LIBRARY_UV2
  libraryUv2 = vec2(poolUV2.d[v * 2u], poolUV2.d[v * 2u + 1u]);
#endif
#endif
}
#endif

#if ENLIGHTEN
// A colour channel of the ambient light: Geomerics' non-linear L1 fit.
float ambientChannel(vec4 sh, vec3 normal) {
  float r1 = dot(sh.yzw, sh.yzw);
  float rs = inversesqrt(max(r1, 0.0001));
  float ratio = (rs * r1) / max(sh.x, 0.0001);
  float q = dot(normal, rs * sh.yzw) * 0.5 + 0.5;
  float qp = exp2(log2(max(q, 0.0001)) * (ratio * 2.0 + 1.0));
  float a = ratio * 2.0 + 2.0;
  float fit = (1.0 - ratio) / (1.0 + ratio) * (1.0 - a * qp) + qp * a;
  return r1 != 0.0 ? fit * sh.x : sh.x;
}

vec3 ambient(vec3 normal) {
  vec3 a = max(vec3(ambientChannel(LightAmbient.sLightAmbientSHR, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHG, normal),
                    ambientChannel(LightAmbient.sLightAmbientSHB, normal)), vec3(0.0));
#if CIN_LIGHTING
  float luminance = dot(a, vec3(0.3, 0.59, 0.11));
  a = LightCin.sLightCinEnlightenSaturation * (a - luminance) + luminance;
  return a * (LightEnv.sLightEnvEnlightenIntensity * LightCin.sLightCinEnlightenIntensity);
#else
  return a * LightEnv.sLightEnvEnlightenIntensity;
#endif
}
#endif

// Every pass of a mesh computes the position by these operations: a depth
// test between passes fails on a difference of one bit.
float row(vec3 v, vec4 r) {
  return fma(v.z, r.z, fma(v.y, r.y, v.x * r.x));
}

#if !SKINNED || !TANGENT
vec3 toWorld(vec3 v) {
  return vec3(row(v, Object.sWorldMatrix[0]), row(v, Object.sWorldMatrix[1]), row(v, Object.sWorldMatrix[2]));
}
#endif

vec4 toClip(vec3 p) {
  vec4 c = p.y * Camera.sViewProjectionMatrix[1];
  c = fma(vec4(p.x), Camera.sViewProjectionMatrix[0], c);
  c = fma(vec4(p.z), Camera.sViewProjectionMatrix[2], c);
  return c + Camera.sViewProjectionMatrix[3];
}

// A zero vector stays usable: the unit diagonal stands in for it.
vec3 unit(vec3 v) {
  float l2 = dot(v, v);
  return l2 > 0.0 ? v * inversesqrt(l2) : vec3(0.57735026);
}

// The coordinates of coordinate slot [slot]: the UV set and the transform of
// the field that the block puts in it.
vec2 slotUv(uint slot) {
  int field = int((Standard.bits.w >> (slot * 4u)) & 15u);
  if (field > STANDARD_FIELD_MASK) return vec2(0.0);
  vec2 set = standardSet(field) == 1u
      ? fma(inUv1, Instance.sTexCoordTransform1.zw, Instance.sTexCoordTransform1.xy)
      : fma(inUv0, Instance.sTexCoordTransform0.zw, Instance.sTexCoordTransform0.xy);
  return standardUv(field, set);
}

void main() {
#if PULLED
  pull();
  // The rows' offsets are in words, the material table's rows four words.
  loadStandard(Instance.materialBase / 4u);
  pulledMaterial = uvec4(Instance.materialBase / 4u, Instance.materialTextures / 4u,
                         floatBitsToUint(Object.sReflectionIntensityShadow), 0u);
  pulledObjectColour = vec4(Object.sObjectDiffuseColor, Object.sObjectAlpha);
  pulledObjectReflection = vec4(Object.sObjectReflectionColor, Object.sObjectReflectionMipCount);
#ifdef MESH_LIBRARY
  libraryBase = Instance.materialMain / 4u;
  pulledMaterial.w = libraryBase;
#endif
#endif
#ifdef MESH_LIBRARY
  libraryEntry = Standard.bits.z >> 16u;
#endif
#if SKINNED
  // Skinning has already put the vertex in the world.
  vec3 w = inWorld;
  vec3 normal = inNormal;
#else
  vec4 p = inPosition;
  vec3 local = fma(p.xyz, Instance.sMeshPositionScale, p.w * Instance.sMeshPositionWScale) + Instance.sMeshPositionOffset;
  vec3 w = toWorld(local) + vec3(Object.sWorldMatrix[0].w, Object.sWorldMatrix[1].w, Object.sWorldMatrix[2].w);
  vec3 normal = unit(toWorld(inNormal));
#endif
#ifdef MESH_LIBRARY
#if LIBRARY_ANIMATED
  // The linear depth is the depth of the position before the vertex
  // function moves it, as the shipped stages' surfaceDepth has it.
  vec3 still = w;
#define DEPTH_POSITION still
#if SKINNED
  w = libraryWorldSkinned(inWorld, inNormal, libraryColor, w);
#else
  w = libraryWorld(inPosition, inNormal, libraryColor, w);
#endif
#endif
#ifdef LIBRARY_SURFACE
  uv = libraryUv(inUv0, inUv1, libraryUv2, libraryColor);
#else
  uv = vec4(slotUv(0u), slotUv(1u));
#endif
#if LIBRARY_DATA
  vertexData = libraryUv1(inUv0, inUv1, libraryUv2, libraryColor);
#endif
#else
  uv = vec4(slotUv(0u), slotUv(1u));
#endif
  vec2 lightmap = vec2(0.0), enlighten = vec2(0.0);
#if ENLIGHTEN
  ambientLight = vec4(0.0);
  ambientSpecular = vec4(0.0);
  if (SHADING != 0.0) {
    vec3 toEye = normalize(Camera.sCameraPosition - w);
    ambientLight = vec4(ambient(normal), 0.0);
    ambientSpecular = vec4(ambient(reflect(-toEye, normal)), 0.0);
  }
  enlighten = inEnlightenUv * Object.sEnlightenUVTransform.xy + Object.sEnlightenUVTransform.zw;
#endif
#if LIGHTMAP
  lightmap = inLightmapUv * Instance.sLightmapTransform.zw + Instance.sLightmapTransform.xy;
#endif
#if LIGHTMAP || ENLIGHTEN
  lightUv = vec4(lightmap, enlighten);
#endif
#if SKINNED && TANGENT
  tangent = inTangent;
#elif TANGENT
  tangent = vec4(unit(toWorld(inTangent.xyz)), inTangent.w);
#else
  // A vertex format without tangents: the exe's shader writes the object's
  // z axis in the world (Ep205's 3259dcd43a6243d2, 1c25e0b380f870f1).
  tangent = vec4(unit(toWorld(vec3(0.0, 0.0, 1.0))), 1.0);
#endif
#ifndef DEPTH_POSITION
#define DEPTH_POSITION w
#endif
  float d = -dot(vec4(DEPTH_POSITION, 1.0), Camera.sTransposeViewZ) / Camera.sCameraFar;
  depth = vec4(0.0, 0.0, 0.0, min(d, 1.0));
  normalOut = vec4(normal, 0.0);
  world = vec4(w, 0.0);
  gl_Position = toClip(w);
}
