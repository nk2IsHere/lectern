#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_clustered.vert
// The pixel stage of Mesh of Minecraft2.exe for a material that the
// standard surface draws, S2's main pass: the clustered local lights, the
// key light's cascades, the cinematic rig, Enlighten, the lightmap and the
// ambient light, then fog, the scene's desaturation and the exposure. The
// light model follows the program's key, the parts that read resources of
// their own static. SHADING is the lighting model, 0 unlit, 1
// diffuse, 2 specular lobes, 3 cloth, 4 water. The surface reads the
// standard block and its textures by role (bodies/standard_surface.glsl).
// GLOW writes the glow target. PULLED reads the block and the layers of the
// texture arrays from the material table. MAPS declares the inputs of the
// normal, specular and emissive maps.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_scene.glsl"
#include "bodies/buffer_light_env.glsl"
#if !ENLIGHTEN
#include "bodies/buffer_light_ambient.glsl"
#endif
#if CIN_LIGHTING
#include "bodies/buffer_light_cin.glsl"
#endif
#if ENV_LIGHTING
#include "bodies/buffer_light_env_data_high.glsl"
#endif

// The statics that the vertex stage declares too come first, in its
// order: a form's id lists them in the order of the effect's table.
// static PULLED
// static LIGHTMAP
// static ENLIGHTEN
// static CIN_LIGHTING
// static GLOW
// static ENV_LIGHTING
// static LINE_DEPTH
// static MAPS

layout(constant_id = 0) const float ENV_KEY_LIGHT = 0.0;
layout(constant_id = 1) const float SHADING = 0.0; // values 0 1 2 3 4
layout(constant_id = 2) const float NORMAL_MAP = 0.0;
layout(constant_id = 3) const float SPECULAR_MAP = 0.0;
layout(constant_id = 4) const float EMISSIVE_MAP = 0.0;
layout(constant_id = 5) const float ENVIRONMENT = 0.0;

#if PULLED
struct PulledObjectView {
  vec3 sObjectDiffuseColor;
  float sObjectAlpha;
  vec3 sObjectReflectionColor;
  float sObjectReflectionMipCount;
  float sReflectionIntensityShadow;
};
PulledObjectView Object;
layout(location = 8) flat in uvec4 pulledMaterial;
layout(location = 9) flat in vec4 pulledObjectColour;
layout(location = 10) flat in vec4 pulledObjectReflection;
#ifndef LIBRARY_SURFACE
uniform texture2DArray Sampler_sMaterialInput0;
#if MAPS
uniform texture2DArray Sampler_sMaterialInput1;
uniform texture2DArray Sampler_sMaterialInput2;
uniform texture2DArray Sampler_sMaterialInput3;
#endif
uniform texture2DArray Sampler_sMaterialInput4;
#endif
#else
#include "bodies/buffer_object.glsl"
#ifndef LIBRARY_SURFACE
uniform texture2D Sampler_sMaterialInput0;
#if MAPS
uniform texture2D Sampler_sMaterialInput1;
uniform texture2D Sampler_sMaterialInput2;
uniform texture2D Sampler_sMaterialInput3;
#endif
uniform texture2D Sampler_sMaterialInput4;
#endif
#endif
#include "bodies/standard_block.glsl"
uniform textureBuffer sBufferShadowCascades;
uniform texture2DArray Sampler_sEVSMShadow0;
uniform texture2D Sampler_HBAO;
#ifndef LIBRARY_SURFACE
uniform sampler s0;
#if MAPS
uniform sampler s1;
uniform sampler s2;
uniform sampler s3;
#endif
uniform sampler s4;
#define Sampler_sMaterialInput0_S s0
#if MAPS
#define Sampler_sMaterialInput1_S s1
#define Sampler_sMaterialInput2_S s2
#define Sampler_sMaterialInput3_S s3
#endif
#define Sampler_sMaterialInput4_S s4
#endif
uniform sampler s5;
#define Sampler_sEVSMShadow0_S s5
#if ENV_LIGHTING
uniform utexture3D Sampler_sLightGrid;
uniform textureBuffer sLightEnvDepthParameters;
uniform texture2DArray Sampler_sLightEnvShadowGoboMap;
uniform sampler s6;
#define Sampler_sLightEnvShadowGoboMap_S s6
#endif
#if CIN_LIGHTING
uniform texture2D Sampler_sEVSMShadow1;
uniform sampler s7;
#define Sampler_sEVSMShadow1_S s7
#endif
#if ENLIGHTEN
uniform texture2DArray Sampler_sEnlightenMap;
uniform sampler s8;
#define Sampler_sEnlightenMap_S s8
#endif
#if LIGHTMAP
uniform texture2DArray Sampler_sLightMap0;
uniform sampler s9;
#define Sampler_sLightMap0_S s9
#endif
#if LINE_DEPTH
uniform texture2D Sampler_sAlphaMeshLinearDepth;
uniform sampler s10;
#define Sampler_sAlphaMeshLinearDepth_S s10
#endif

layout(location = 0) in vec4 uv; // TEXCOORD0
#if LIGHTMAP || ENLIGHTEN
layout(location = 1) in vec4 lightUv; // TEXCOORD2
#endif
layout(location = 2) in vec4 tangentIn; // TEXCOORD3
layout(location = 3) in vec4 depth; // TEXCOORD4
layout(location = 4) in vec4 normalIn; // TEXCOORD5
layout(location = 5) in vec4 world; // TEXCOORD6
#if ENLIGHTEN
layout(location = 6) in vec4 ambientLight; // COLOR0
layout(location = 7) in vec4 ambientSpecular; // COLOR1
#endif
// A library form of an episode's cook (mesh_clustered.vert). LIBRARY_SURFACE
// draws the entry's custom surface over the texture inputs of the library.
#ifdef MESH_LIBRARY
#if LIBRARY_DATA
layout(location = 11) in vec4 vertexData; // TEXCOORD1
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
#endif
layout(location = 0) out vec4 o0;
#if GLOW
layout(location = 1) out vec4 o1;
#endif

#ifdef LIBRARY_SURFACE
// A custom surface sets a sheen's colour where the program has direct light.
#define LIBRARY_LOBE (FEATURE(ENV_LIGHTING) || FEATURE(ENV_KEY_LIGHT) || FEATURE(CIN_LIGHTING))
#include "bodies/library.glsl"
#else
#include "bodies/standard_surface.glsl"
#endif
#include "bodies/mesh_light.glsl"

void main() {
#if PULLED
  loadStandard(pulledMaterial.x);
  Object.sObjectDiffuseColor = pulledObjectColour.xyz;
  Object.sObjectAlpha = pulledObjectColour.w;
  Object.sObjectReflectionColor = pulledObjectReflection.xyz;
  Object.sObjectReflectionMipCount = pulledObjectReflection.w;
  Object.sReflectionIntensityShadow = uintBitsToFloat(pulledMaterial.z);
#ifdef MESH_LIBRARY
  libraryBase = pulledMaterial.w;
#endif
#endif
#ifdef MESH_LIBRARY
  libraryEntry = Standard.bits.z >> 16u;
#endif
  vec3 position = world.xyz;
  SurfaceIn s;
  s.uv0 = uv.xy;
  s.uv1 = uv.zw;
#ifdef LIBRARY_SURFACE
  s.position = position;
  s.vertexNormal = normalIn.xyz;
  s.tangent = tangentIn;
  s.color = vec4(0.0);
#if LIBRARY_DATA
  s.vertexData = vertexData;
#else
  s.vertexData = vec4(0.0);
#endif
#endif
  // The shipped shaders normalise only for a surface that reflects, and
  // then every light term shares it. The rest read the interpolated normal
  // as is.
  vec3 normal = normalIn.xyz;
  if (surfaceReflects()) normal = normalize(normal);
  if (standardDraws(STANDARD_TWO_SIDED)) normal = gl_FrontFacing ? normal : -normal;
  shadowNormal = normal;
  if (FEATURE(NORMAL_MAP)) {
    vec3 geometric = normalize(normalIn.xyz);
    shadowNormal = geometric;
    vec3 tangent = normalize(tangentIn.xyz);
    vec3 bitangent = cross(geometric, tangent) * tangentIn.w;
    vec3 mapped = normalize(surfaceNormal(s));
    normal = mapped.x * tangent + mapped.y * bitangent + mapped.z * geometric;
  }
  vec3 toEye = normalize(Camera.sCameraPosition - position);
  s.normal = normal;
  if (surfaceReflects()) s.sphere = reflect(-toEye, normal).xy * 0.5 + 0.5;
  SurfaceOut m;
  m.alpha = 1.0;
  m.glow = 0.0;
  m.emissive = vec3(0.0);
  m.albedo = vec3(0.0);
  m.specular = vec3(0.0);
  m.gloss = 0.0;
  m.glowAlpha = 0.0;
  surface(s, m);
  vec3 colour;
  if (SHADING == 0.0) {
    colour = m.emissive;
  } else {
    vec3 light, specular;
    lightPixel(m, position, normal, toEye, light, specular);
    vec3 tint = standardHas(STANDARD_UNTINTED) ? vec3(1.0) : Object.sObjectDiffuseColor;
    colour = light * (m.albedo * tint) + m.emissive;
    if (SHADING >= 2.0) colour += specular * m.specular;
  }
  colour = fog(colour, position - Camera.sCameraPosition);

  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  colour = mix(colour, luminance * Scene.sColorPlaneColor.xyz, Scene.sColorPlaneColor.w);
  colour *= Camera.sExposure;

  // Behind the transparent layer in front, this one fades by that layer's
  // cover.
#if LINE_DEPTH
  if (standardDraws(STANDARD_ALPHA_LAYER)) {
    vec4 layer = texture(sampler2D(Sampler_sAlphaMeshLinearDepth, Sampler_sAlphaMeshLinearDepth_S),
                         gl_FragCoord.xy * Camera.sBackbufferParams.xy);
    if (depth.w >= layer.x + layer.y * 0.003921569 - 0.000001 && 0.0 >= layer.z) {
      m.alpha *= 1.0 - layer.w;
      m.glowAlpha *= 1.0 - layer.w;
    }
  }
#endif
  if (!standardDraws(STANDARD_NO_CLAMP)) colour = min(colour, vec3(4.0));
  o0 = vec4(colour, m.alpha);
#if GLOW
  o1 = vec4(Camera.sExposedColorToBuffer * m.glow, 0.0, 0.0, m.glowAlpha);
#endif
}
