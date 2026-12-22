#version 460 core
// vertex particle/particle.vert
// Particle of Minecraft2.exe. The sprite's texel, or two frames of its sheet
// blended with SMOOTH_ANIMATION, times the particle's colour. A soft
// particle fades where it nears the opaque depth. Fog, the scene's
// desaturation and the exposure follow. AIR is the form of a look's frame,
// which takes the look's air at the particle's own depth, 2 for a particle
// that adds its light to the scene.
precision highp float;

#include "bodies/effect.glsl"
#include "bodies/post.glsl"
// static AIR 0 1 2
#if AIR
#include "bodies/look_values.glsl"
#else
#include "bodies/buffer_scene.glsl"
#endif
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_light_env.glsl"
#include "bodies/buffer_instance.glsl"

layout(constant_id = 2) const float ROTATION_3D = 0.0;
layout(constant_id = 4) const float SMOOTH_ANIMATION = 0.0;
layout(constant_id = 5) const float SOFT_DEPTH_TEST = 0.0;
layout(constant_id = 9) const float ALPHA_TEST = 0.0;

uniform texture2D Sampler_sDiffuseMap;
uniform texture2D Sampler_sLinearDepthMap;
uniform sampler s0;
uniform sampler s1;
#define Sampler_sDiffuseMap_S s0
#define Sampler_sLinearDepthMap_S s1
#if AIR
uniform texture3D Sampler_sLookAir;
uniform sampler s2;
#define Sampler_sLookAir_S s2
#include "bodies/look_air.glsl"
#endif

layout(location = 0) in vec4 colour; // TEXCOORD0
layout(location = 1) in vec4 sheet; // TEXCOORD1
layout(location = 2) in vec4 nextSheet; // TEXCOORD2
layout(location = 3) in vec4 soft; // TEXCOORD5
layout(location = 0) out vec4 o0;

// The opaque depth's distance behind the particle, in units of half the far
// plane, as a fade over that range. A particle with 3D rotation, even
// facing, finds its pixel from the window position.
float softFade() {
  vec2 uv = soft.xy;
  float depth = soft.z;
  if (FEATURE(ROTATION_3D)) {
    uv = gl_FragCoord.xy * Camera.sBackbufferParams.xy;
    depth = FEATURE(SMOOTH_ANIMATION) ? nextSheet.w : soft.x;
  }
  float behind = SAMPLE(Sampler_sLinearDepthMap, uv).x - depth;
  return clamp(behind * (Camera.sCameraFar + Camera.sCameraFar), 0.0, 1.0);
}

void main() {
  float desaturation = (1.0 - sheet.z) * Scene.sColorPlaneColor.w;
  vec4 texel;
  if (FEATURE(SMOOTH_ANIMATION)) {
    vec4 first = SAMPLE(Sampler_sDiffuseMap, sheet.xy);
    texel = fma(nextSheet.zzzz, SAMPLE(Sampler_sDiffuseMap, nextSheet.xy) - first, first);
  } else {
    texel = SAMPLE(Sampler_sDiffuseMap, sheet.xy);
  }
  vec3 fog = LightEnv.sLightEnvFogColor;
  vec3 c = fma(texel.rgb, colour.rgb, -fog);
  float alpha = texel.a * colour.a;
  if (FEATURE(SOFT_DEPTH_TEST)) alpha = softFade() * alpha;
  if (FEATURE(ALPHA_TEST) && Instance.sAlphaRef >= alpha) discard;
  c = fma(sheet.www, c, fog);
  float luminance = fma(c.b, 0.11, fma(c.g, 0.59, c.r * 0.3));
  c = fma(vec3(desaturation), fma(vec3(luminance), Scene.sColorPlaneColor.rgb, -c), c);
  c *= Camera.sExposure;
#if AIR
  c = throughAir(c, AIR == 2 ? 1.0 : 0.0);
#endif
  o0 = vec4(c, alpha);
}
