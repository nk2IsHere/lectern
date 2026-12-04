#version 460 core
// vertex post/smaa_final.vert
// FX_SMAA_Final of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"

uniform texture2D Sampler_sPostInput0;
uniform texture2D Sampler_sPostInput1;
uniform sampler s0;
uniform sampler s1;
#define Sampler_sPostInput0_S s0
#define Sampler_sPostInput1_S s1

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 1) in vec4 in1;
#define IN_TEXCOORD2 in1
layout(location = 0) out vec4 o0;

// SMAA's neighbourhood blending: move the sample toward the stronger edge.
void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  float left = SAMPLE(Sampler_sPostInput1, uv).x, top = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD2.zw).y;
  float right = SAMPLE(Sampler_sPostInput1, uv).z, bottom = SAMPLE(Sampler_sPostInput1, IN_TEXCOORD2.xy).w;
  if (left + top + right + bottom < 0.00001) {
    OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, uv));
    return;
  }
  float horizontal = right < bottom ? bottom : -right;
  float vertical = left < top ? top : -left;
  vec2 offset = abs(vertical) < abs(horizontal) ? vec2(horizontal, 0.0) : vec2(0.0, vertical);
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, offset * Camera.sBackbufferParams.xy + uv));
}
