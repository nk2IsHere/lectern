#version 460 core
// The vertex stage of MakeMipLevel_Array: the quad's texture coordinates a
// quarter texel of the level drawn to the right and down.
precision highp float;

#include "bodies/buffer_camera.glsl"

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

invariant gl_Position;
layout(location = 0) out vec4 uv;

void main() {
  uv = vec4(fma(Camera.sBackbufferParams.xy, vec2(0.25), vsi1_TEXCOORD0), 0.0, 0.0);
  gl_Position = vsi0_POSITION0;
}
