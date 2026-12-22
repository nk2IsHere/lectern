#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_clustered.vert
// The physically based pixel stage of a standard material, which a
// build-time mod's look chooses in the place of mesh_clustered. It takes the
// same lights with a GGX highlight, a reflection of the sky, light through
// leaves and the values that the look's table gives the base texture. The
// second target receives the glow in x and the share of a bright highlight
// in y.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/look_values.glsl"
#include "bodies/buffer_light_env.glsl"
#if !ENLIGHTEN
#include "bodies/buffer_light_ambient.glsl"
#endif
#if CIN_LIGHTING
#include "bodies/buffer_light_cin.glsl"
#endif
#include "bodies/buffer_light_env_data_high.glsl"

// static PULLED
// static LIGHTMAP
// static ENLIGHTEN
// static CIN_LIGHTING
// static MAPS

#define ENV_LIGHTING 1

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
};
PulledObjectView Object;
layout(location = 8) flat in uvec4 pulledMaterial;
layout(location = 9) flat in vec4 pulledObjectColour;
layout(location = 10) flat in vec4 pulledObjectReflection;
uniform texture2DArray Sampler_sMaterialInput0;
#if MAPS
uniform texture2DArray Sampler_sMaterialInput1;
uniform texture2DArray Sampler_sMaterialInput2;
uniform texture2DArray Sampler_sMaterialInput3;
#endif
uniform texture2DArray Sampler_sMaterialInput4;
#else
#include "bodies/buffer_object.glsl"
uniform texture2D Sampler_sMaterialInput0;
#if MAPS
uniform texture2D Sampler_sMaterialInput1;
uniform texture2D Sampler_sMaterialInput2;
uniform texture2D Sampler_sMaterialInput3;
#endif
uniform texture2D Sampler_sMaterialInput4;
#endif
#include "bodies/standard_block.glsl"
uniform textureBuffer sBufferShadowCascades;
uniform texture2DArray Sampler_sEVSMShadow0;
uniform texture2D Sampler_sCascadeDepth;
uniform texture2D Sampler_sGlassShadow;
uniform texture2D Sampler_HBAO;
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
uniform sampler s5;
#define Sampler_sEVSMShadow0_S s5
uniform utexture3D Sampler_sLightGrid;
uniform textureBuffer sLightEnvDepthParameters;
uniform texture2DArray Sampler_sLightEnvShadowGoboMap;
uniform sampler s6;
#define Sampler_sLightEnvShadowGoboMap_S s6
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
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

#include "bodies/standard_surface.glsl"
#include "bodies/mesh_light.glsl"
#include "bodies/lit_material.glsl"
#include "bodies/lit_light.glsl"

void main() {
#if PULLED
  loadStandard(pulledMaterial.x);
  Object.sObjectDiffuseColor = pulledObjectColour.xyz;
  Object.sObjectAlpha = pulledObjectColour.w;
#endif
  vec3 position = world.xyz;
  SurfaceIn s;
  s.uv0 = uv.xy;
  s.uv1 = uv.zw;
  vec3 normal = normalize(normalIn.xyz);
  if (standardDraws(STANDARD_TWO_SIDED) && !gl_FrontFacing) normal = -normal;
  shadowNormal = normal;
  vec3 side = normal;
  if (FEATURE(NORMAL_MAP)) {
    vec3 tangent = normalize(tangentIn.xyz);
    vec3 bitangent = cross(normal, tangent) * tangentIn.w;
    vec3 mapped = normalize(surfaceNormal(s));
    normal = normalize(mapped.x * tangent + mapped.y * bitangent + mapped.z * normal);
  }
  vec3 toEye = normalize(Camera.sCameraPosition - position);
  s.normal = normal;
  s.sphere = reflect(-toEye, normal).xy * 0.5 + 0.5;
  SurfaceOut m;
  m.alpha = 1.0;
  m.glow = 0.0;
  m.emissive = vec3(0.0);
  m.albedo = vec3(0.0);
  m.specular = vec3(0.0);
  m.gloss = 0.0;
  m.glowAlpha = 0.0;
  surface(s, m);
  LitGrid grid = litGrid(s, position);
  LitMaterial lm = litMaterial(s, m, grid, side, normal);
  if (!standardHas(STANDARD_UNTINTED)) {
    lm.diffuse *= Object.sObjectDiffuseColor;
    lm.through *= Object.sObjectDiffuseColor;
  }

  LitSum light = litPixel(lm, grid, position, toEye);
  vec3 colour = light.diffuse + lm.emissive;
  // A see-through surface keeps its highlights at their full strength. The
  // colour is weighted by the alpha when it is blended.
  float shine = dot(light.specular, vec3(0.3, 0.59, 0.11));
  if (standardHas(STANDARD_ALPHA_BLEND)) {
    float alpha = clamp(m.alpha + min(shine, 1.0) * (1.0 - m.alpha), 0.001, 1.0);
    colour = (colour * m.alpha + light.specular) / alpha;
    m.alpha = alpha;
  } else {
    colour += light.specular;
  }
  colour = fog(colour, position - Camera.sCameraPosition);

  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  colour = mix(colour, luminance * Scene.sColorPlaneColor.xyz, Scene.sColorPlaneColor.w);
  colour *= Camera.sExposure;
  o0 = vec4(min(colour, vec3(LIT_BRIGHTEST)), m.alpha);
  float glow = standardHas(LIT_NO_GLOW) ? 0.0 : Camera.sExposedColorToBuffer * m.glow;
  float bright = smoothstep(Scene.lookSurface.y, 2.0 * Scene.lookSurface.y, shine);
  // The light of an emissive texel is above white already. Lava and the other
  // surfaces of the shipped programs end at white and have four times its
  // share.
  o1 = vec4(0.25 * max(glow, lm.glow), bright, 0.0, m.glowAlpha);
}
