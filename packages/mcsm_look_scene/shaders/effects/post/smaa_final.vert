#version 460 core
// The vertex stage of FX_SMAA_Final: the pixel and the weights' texels to
// its right and below.
precision highp float;

#include "bodies/buffer_camera.glsl"

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

invariant gl_Position;
layout(location = 0) out vec4 pixel;
layout(location = 1) out vec4 neighbours;

void main() {
  vec2 uv = vsi1_TEXCOORD0;
  pixel = vec4(uv, 0.0, 0.0);
  neighbours = fma(Camera.sBackbufferParams.xyxy, vec4(1.0, 0.0, 0.0, 1.0),
                   uv.xyxy);
  gl_Position = vsi0_POSITION0;
}
