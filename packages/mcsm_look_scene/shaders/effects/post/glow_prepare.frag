#version 460 core
// vertex post/screen.vert
// FX_GlowPrepare of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_post.glsl"

uniform texture2D Sampler_sPostInput0;
uniform texture2D Sampler_sPostInput1;
uniform sampler s0;
uniform sampler s1;
#define Sampler_sPostInput0_S s0
#define Sampler_sPostInput1_S s1

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// What glows: the glow target, or what is bright past a threshold; stored with
// its peak in alpha, in 8-bit steps, so the blurs can keep the range.
void main() {
  float glow = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD0.xy).x * Camera.sBufferToExposedColor;
  vec3 c = SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.xy).rgb * Camera.sBufferToExposedColor;
  float grey = dot(c, vec3(0.33333334));
  float bright = clamp(grey - Post.sBloomThreshold, 0.0, 1.0) * Post.sBloomIntensity;
  vec3 v = max(glow, bright) * c * 0.5;
  float peak = min(max(max(max(v.z, 0.000001), v.y), v.x), 1.0);
  peak = ceil(peak * 255.0) * 0.003921569;
  OUT(o0, vec4(v / peak, peak));
}
