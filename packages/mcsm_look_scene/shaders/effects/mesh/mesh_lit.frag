#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_clustered.vert
// The physically based pixel stage of a standard material, which a build-time
// mod's look chooses in the place of mesh_clustered. It takes the same lights
// with a GGX highlight, a reflection of the sky, light through leaves and the
// values that the look's table gives the base texture. The second target
// receives the glow in x, the share of a bright highlight in y and 1 in z for
// a surface that mirrors the screen (post/mirror_marks.frag). AIR is the form
// of a blended surface, which takes the look's air at its own depth. With
// SHIPPED it keeps the light of mesh_clustered. GLASS is the form of a
// see-through pane, which refracts the scene behind it. REFLECT shows the
// scene in smooth surfaces (bodies/look_mirror.glsl). BOUNCE takes the light
// of the surroundings from the look (bodies/look_sides.glsl).
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/look_values.glsl"
#include "bodies/buffer_light_env.glsl"
// The look's own light takes a share of the ambient colours, also beside
// Enlighten.
#define AMBIENT BOUNCE
#if !ENLIGHTEN || BOUNCE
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
// static AIR
// static GLASS
// static BOUNCE

#define ENV_LIGHTING 1

layout(constant_id = 0) const float ENV_KEY_LIGHT = 0.0;
layout(constant_id = 1) const float SHADING = 0.0; // values 0 1 2 3 4
layout(constant_id = 2) const float NORMAL_MAP = 0.0;
layout(constant_id = 3) const float SPECULAR_MAP = 0.0;
layout(constant_id = 4) const float EMISSIVE_MAP = 0.0;
layout(constant_id = 5) const float ENVIRONMENT = 0.0;
#if AIR
layout(constant_id = 6) const float ADDS = 0.0;
layout(constant_id = 7) const float SHIPPED = 0.0;
#endif
layout(constant_id = 8) const float REFLECT = 0.0;
// 1 for a block and 2 for one that lets light through, such as leaves. Both are
// opaque and have no glow of the table's own, no glass and the range of a
// texture of one block (mcsm_look's litFormOf).
layout(constant_id = 9) const float FORM = 0.0; // values 0 1 2
// A blended form draws after the copy of this frame's scene.
#define MIRROR_NOW (AIR || GLASS)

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
#if AIR
uniform texture2D Sampler_sAlphaMeshLinearDepth;
uniform sampler s10;
#define Sampler_sAlphaMeshLinearDepth_S s10
uniform texture3D Sampler_sLookAir;
uniform sampler s11;
#define Sampler_sLookAir_S s11
#endif

uniform texture2D Sampler_sLookTrace;
uniform texture2D Sampler_sLookTraceOther;
uniform texture2D Sampler_sLookMirror;
uniform sampler s14;
#define Sampler_sLookMirror_S s14
#if GLASS
uniform texture2D Sampler_sLinearDepthMap;
uniform texture2D Sampler_sLookBehind;
uniform sampler s12;
#define Sampler_sLookBehind_S s12
#endif

#if BOUNCE
#include "Gi/bodies/probe_block.glsl"
uniform textureBuffer giProbes;
uniform texture2D giIrradiance;
uniform texture2D giDistance;
uniform sampler s13;
#define giIrradiance_S s13
#define giDistance_S s13
#define GI_SAMPLER s13
#include "Gi/bodies/gi_probes.glsl"
uniform utexture3D giCells;
uniform texture2D giSides;
uniform texture2D giSidesLamps;
#include "bodies/look_sides.glsl"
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

#define SURFACE_OPAQUE (FORM != 0.0)
#include "bodies/standard_surface.glsl"
#if MAPS
#include "bodies/lit_moving.glsl"
#endif
#include "bodies/mesh_light.glsl"
#include "bodies/lit_material.glsl"
#include "bodies/look_caustics.glsl"
#include "bodies/lit_light.glsl"
#if AIR
#include "bodies/look_air.glsl"

// The share of the pixel that shows behind the transparent layer in front,
// as in mesh_clustered.
float beforeLayer() {
  if (!standardDraws(STANDARD_ALPHA_LAYER)) return 1.0;
  vec4 layer = texture(sampler2D(Sampler_sAlphaMeshLinearDepth, Sampler_sAlphaMeshLinearDepth_S),
                       gl_FragCoord.xy * Camera.sBackbufferParams.xy);
  bool behind = depth.w >= layer.x + layer.y * 0.003921569 - 0.000001 && 0.0 >= layer.z;
  return behind ? 1.0 - layer.w : 1.0;
}

// The pixel with the light of mesh_clustered.
void shipped(SurfaceIn s, vec3 position, vec3 normal, vec3 toEye, SurfaceOut m) {
  vec3 colour = m.emissive;
  if (SHADING != 0.0) {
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
  if (!standardDraws(STANDARD_NO_CLAMP)) colour = min(colour, vec3(4.0));
  float shows = beforeLayer();
  o0 = vec4(throughAir(colour, ADDS), m.alpha * shows);
  o1 = vec4(Camera.sExposedColorToBuffer * m.glow, 0.0, 0.0, m.glowAlpha * shows);
}
#endif

#if GLASS
// The difference that the lean [tilt] of the pane makes to the scene behind
// it. The shift is a few pixels at most and leaves out what stands before the
// pane.
vec3 bentScene(vec3 tilt, float away) {
  float most = litBits(Standard.bits.y, 25, 7) * 8.0 / 1080.0;
  vec2 across = vec2(dot(tilt, vec3(Camera.sViewMatrix[0].x, Camera.sViewMatrix[1].x, Camera.sViewMatrix[2].x)),
                     -dot(tilt, vec3(Camera.sViewMatrix[0].y, Camera.sViewMatrix[1].y, Camera.sViewMatrix[2].y)));
  across *= 50.0;
  across *= most / max(1.0, length(across)) / max(1.0, away * 0.1);
  ivec2 size = textureSize(Sampler_sLinearDepthMap, 0);
  vec2 at = gl_FragCoord.xy * Camera.sBackbufferParams.xy;
  vec2 bent = clamp(at + across * vec2(float(size.y) / float(size.x), 1.0), vec2(0.0), vec2(1.0));
  float ground = texelFetch(Sampler_sLinearDepthMap, min(ivec2(bent * vec2(size)), size - 1), 0).x;
  if (ground < depth.w) return vec3(0.0);
  return textureLod(sampler2D(Sampler_sLookBehind, Sampler_sLookBehind_S), bent, 0.0).rgb -
         textureLod(sampler2D(Sampler_sLookBehind, Sampler_sLookBehind_S), at, 0.0).rgb;
}
#endif

void main() {
#if PULLED
  loadStandard(pulledMaterial.x);
  Object.sObjectDiffuseColor = pulledObjectColour.xyz;
  Object.sObjectAlpha = pulledObjectColour.w;
  Object.sObjectReflectionColor = pulledObjectReflection.xyz;
  Object.sObjectReflectionMipCount = pulledObjectReflection.w;
  Object.sReflectionIntensityShadow = uintBitsToFloat(pulledMaterial.z);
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
#if AIR
  if (SHIPPED > 0.5) {
    shipped(s, position, normal, toEye, m);
    return;
  }
#endif
#if MAPS
  litMoving(s, position, m);
#endif
  LitGrid grid = litGrid(s, position);
  LitMaterial lm = litMaterial(s, m, grid, side, normal);
  if (!standardHas(STANDARD_UNTINTED)) {
    lm.diffuse = half3(lm.diffuse * Object.sObjectDiffuseColor);
    lm.through = half3(lm.through * Object.sObjectDiffuseColor);
  }

  LitSum light = litPixel(lm, grid, position, toEye);
  vec3 colour = light.diffuse + lm.emissive;
  // A pane keeps its highlights at their full strength. The colour is weighted
  // by the alpha when it is blended. The empty texels around a flower on a card
  // are no pane and have none.
  if (litHas(STANDARD_ALPHA_BLEND) && !litHas(LIT_GLASS)) light.specular = half3(light.specular * m.alpha);
  float shine = dot(light.specular, vec3(0.3, 0.59, 0.11));
  if (litHas(STANDARD_ALPHA_BLEND)) {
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
  colour = min(colour, vec3(LIT_BRIGHTEST));
#if AIR
  colour = throughAir(colour, ADDS);
  float shows = beforeLayer();
  m.alpha *= shows;
  m.glowAlpha *= shows;
#endif
#if GLASS
  // The blend leaves the straight scene, thus the pane adds the difference.
  // The far side of a block of glass would add it a second time. That side has
  // dimmed the scene already, thus the near one adds a part.
  m.alpha = max(m.alpha, 0.02);
  if (gl_FrontFacing) colour += bentScene(lm.normal - lm.side, length(Camera.sCameraPosition - position)) * (0.6 * (1.0 - m.alpha) / m.alpha);
#endif
  o0 = vec4(colour, m.alpha);
  float glow = standardHas(LIT_NO_GLOW) ? 0.0 : Camera.sExposedColorToBuffer * m.glow;
  float bright = smoothstep(Scene.lookSurface.y, 2.0 * Scene.lookSurface.y, shine);
  // The light of an emissive texel is above white already. Lava and the other
  // surfaces of the shipped programs end at white and have four times its
  // share.
  o1 = vec4(0.25 * max(glow, lm.glow), bright, ceil(light.mirrors), m.glowAlpha);
}
