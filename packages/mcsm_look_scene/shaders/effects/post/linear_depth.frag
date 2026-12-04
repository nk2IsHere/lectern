#version 460 core
// vertex post/screen.vert
// FX_CreateLinearDepth of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"

uniform texture2D Sampler_sDepthBufferMap;
uniform sampler s0;
#define Sampler_sDepthBufferMap_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// Device depth to linear depth, by the camera's two projection terms.
void main() {
  float depth = SAMPLE(Sampler_sDepthBufferMap, IN_TEXCOORD0.xy).x;
  OUT(o0, vec4(Camera.sUnprojectDepthParam.y / (depth - Camera.sUnprojectDepthParam.x)));
}
