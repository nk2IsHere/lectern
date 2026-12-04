#version 460 core
// vertex post/gaussian_blur.vert
// FX_GaussianBlur of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"

uniform texture2D Sampler_sPostInput0;
uniform sampler s0;
#define Sampler_sPostInput0_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 1) in vec4 in1;
#define IN_TEXCOORD2 in1
layout(location = 2) in vec4 in2;
#define IN_TEXCOORD4 in2
layout(location = 0) out vec4 o0;

// Five taps of 1 4 6 4 1, placed by the vertex stage.
vec4 tap(vec2 uv) { return SAMPLE(Sampler_sPostInput0, uv); }

void main() {
  vec4 sum = tap(IN_TEXCOORD0.zw) * 0.25;
  sum = fma(tap(IN_TEXCOORD0.xy), vec4(0.0625), sum);
  vec4 centre = tap(IN_TEXCOORD2.xy);
  sum = fma(centre, vec4(0.375), sum);
  sum = fma(tap(IN_TEXCOORD2.zw), vec4(0.25), sum);
  sum = fma(tap(IN_TEXCOORD4.xy), vec4(0.0625), sum);
  OUT(o0, sum);
}
