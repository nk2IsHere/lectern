#version 460 core
// vertex post/mip.vert
// MakeMipLevel_Array of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"

uniform texture2DArray Sampler_sPostInput0;
uniform sampler s0;
#define Sampler_sPostInput0_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// A mip level of a texture array's first layer.
void main() {
  OUT(o0, texture(sampler2DArray(Sampler_sPostInput0, Sampler_sPostInput0_S), vec3(IN_TEXCOORD0.xy, 0.0)));
}
