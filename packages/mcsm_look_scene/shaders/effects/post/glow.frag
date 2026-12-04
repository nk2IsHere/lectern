#version 460 core
// vertex post/screen.vert
// FX_Glow of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"

uniform texture2D Sampler_sPostInput0;
uniform texture2D Sampler_sPostInput1;
uniform texture2D Sampler_sPostInput2;
uniform texture2D Sampler_sPostInput3;
uniform texture2D Sampler_sPostInput4;
uniform sampler s0;
uniform sampler s1;
uniform sampler s2;
uniform sampler s3;
uniform sampler s4;
#define Sampler_sPostInput0_S s0
#define Sampler_sPostInput1_S s1
#define Sampler_sPostInput2_S s2
#define Sampler_sPostInput3_S s3
#define Sampler_sPostInput4_S s4

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// The four glow levels back over the scene, each at twice its stored peak.
vec3 level(vec4 c) {
  return c.rgb * (c.a + c.a);
}

void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 sum = level(SAMPLE(Sampler_sPostInput2, uv));
  sum += level(SAMPLE(Sampler_sPostInput1, uv));
  sum += level(SAMPLE(Sampler_sPostInput3, uv));
  sum += level(SAMPLE(Sampler_sPostInput4, uv));
  sum += SAMPLE(Sampler_sPostInput0, uv).rgb * Camera.sBufferToExposedColor;
  OUT(o0, vec4(sum * Camera.sExposedColorToBuffer, 1.0));
}
