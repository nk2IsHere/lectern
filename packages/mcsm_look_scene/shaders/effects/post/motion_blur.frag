#version 460 core
// vertex post/screen.vert
// FX_MotionBlur of Minecraft2.exe.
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

// Sixteen steps along the pixel's velocity, taking only what moves itself.
vec2 velocity(vec2 stored) {
  return stored * 2.0 - 1.0;
}

void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 v = velocity(SAMPLE(Sampler_sPostInput1, uv).zw);
  vec2 along = vec2(v.x, -v.y) * Post.sMotionBlurIntensity;
  vec3 sum = SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor;
  float count = 1.0;
  for (float i = 0.0; i < 16.0; i += 1.0) {
    vec2 at = along * i * 0.0625 + uv;
    vec2 there = velocity(SAMPLE_LOD(Sampler_sPostInput1, at).zw);
    if (dot(there, there) > 0.0025000002) {
      sum += SAMPLE_LOD(Sampler_sPostInput0, at).rgb * Camera.sBufferToExposedColor;
      count += 1.0;
    }
  }
  OUT(o0, vec4(sum / count * Camera.sExposedColorToBuffer, 1.0));
}
