#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_clustered.vert
// The pixel stage of a standard material of the sky, which a build-time mod's
// look chooses in the place of mesh_clustered. PART is what it draws
// (mcsm_look's SkyPart). The dome has the look's sky by the direction of the
// view over a share of the shipped colour. The disc of the sun or the moon is a
// square whose halo the dome draws. The disc and the stars have sharp texels.
// Their brightness is the shipped one, which the scenes change with the time of
// day.
precision highp float;
precision highp int;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_scene.glsl"
#include "bodies/buffer_light_env.glsl"
#include "bodies/buffer_light_ambient.glsl"
#if CIN_LIGHTING
#include "bodies/buffer_light_cin.glsl"
#endif
#if ENV_LIGHTING
#include "bodies/buffer_light_env_data_high.glsl"
#endif

// static CIN_LIGHTING
// static ENV_LIGHTING

#define PULLED 0
#define LIGHTMAP 0
#define ENLIGHTEN 0
#define MAPS 0

layout(constant_id = 0) const float ENV_KEY_LIGHT = 0.0;
layout(constant_id = 1) const float SHADING = 0.0; // values 0 1 2 3 4
layout(constant_id = 2) const float NORMAL_MAP = 0.0;
layout(constant_id = 3) const float SPECULAR_MAP = 0.0;
layout(constant_id = 4) const float EMISSIVE_MAP = 0.0;
layout(constant_id = 5) const float ENVIRONMENT = 0.0;
layout(constant_id = 6) const float PART = 0.0;

#include "bodies/buffer_object.glsl"
uniform texture2D Sampler_sMaterialInput0;
uniform texture2D Sampler_sMaterialInput4;
#include "bodies/standard_block.glsl"
uniform textureBuffer sBufferShadowCascades;
uniform texture2DArray Sampler_sEVSMShadow0;
uniform texture2D Sampler_HBAO;
uniform sampler s0;
uniform sampler s4;
#define Sampler_sMaterialInput0_S s0
#define Sampler_sMaterialInput4_S s4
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

layout(location = 0) in vec4 uv; // TEXCOORD0
layout(location = 2) in vec4 tangentIn; // TEXCOORD3
layout(location = 3) in vec4 depth; // TEXCOORD4
layout(location = 4) in vec4 normalIn; // TEXCOORD5
layout(location = 5) in vec4 world; // TEXCOORD6
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

#include "bodies/standard_surface.glsl"
#include "bodies/mesh_light.glsl"
#include "bodies/look_sky.glsl"

const float DOME = 1.0;
const float DISC = 3.0;

void main() {
  vec3 position = world.xyz;
  SurfaceIn s;
  s.uv0 = uv.xy;
  s.uv1 = uv.zw;
  vec3 normal = normalize(normalIn.xyz);
  shadowNormal = normal;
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
  if (PART != DOME && standardHas(STANDARD_BASE)) {
    vec2 at = standardCoordinates(s, STANDARD_FIELD_BASE);
    ivec2 size = textureSize(Sampler_sMaterialInput0, 0);
    ivec2 cell = ivec2(floor(fract(at) * vec2(size)));
    vec3 texel = texelFetch(Sampler_sMaterialInput0, clamp(cell, ivec2(0), size - 1), 0).rgb;
    if (PART == DISC) {
      // The texture has the square in its middle quarter and a halo around it.
      vec2 off = abs(at - 0.5);
      if (skyBlock.disc.w > 0.0 && max(off.x, off.y) > 0.125) texel = vec3(0.0);
      texel *= skyBlock.square.rgb;
    } else {
      texel *= skyBlock.square.w;
    }
    vec3 sharp = texel * Standard.baseColor.xyz;
    if (SHADING == 0.0) m.emissive = sharp;
    else m.albedo = sharp;
  }

  vec3 colour = m.emissive;
  if (SHADING != 0.0) {
    vec3 light, specular;
    lightPixel(m, position, normal, toEye, light, specular);
    vec3 tint = standardHas(STANDARD_UNTINTED) ? vec3(1.0) : Object.sObjectDiffuseColor;
    colour = light * (m.albedo * tint) + m.emissive;
  }
  if (PART == DOME) {
    // The fog of the scene is the bright band at the horizon of many skies.
    colour = fog(colour, position - Camera.sCameraPosition);
    vec3 view = -toEye;
    colour = mix(colour, skyColour(view), skyBlock.horizon.w) + skyHalo(view);
    colour *= skyGrain(gl_FragCoord.xy);
  }
  float luminance = dot(colour, vec3(0.3, 0.59, 0.11));
  colour = mix(colour, luminance * Scene.sColorPlaneColor.xyz, Scene.sColorPlaneColor.w);
  colour *= Camera.sExposure;
  if (!standardDraws(STANDARD_NO_CLAMP)) colour = min(colour, vec3(4.0));
  o0 = vec4(colour, m.alpha);
  o1 = vec4(0.0, 0.0, 0.0, m.glowAlpha);
}
