#version 460 core
// vertex post/screen.vert
// FX_NewDepthOfFieldPrepareHalf of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"

uniform texture2D Sampler_NewDepthOfField;
uniform sampler s0;
#define Sampler_NewDepthOfField_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// Depth of field's input at half size.
void main() {
  OUT(o0, SAMPLE(Sampler_NewDepthOfField, IN_TEXCOORD0.xy));
}
