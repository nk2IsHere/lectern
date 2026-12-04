#version 460 core
// The vertex stage of FX_SMAA_BlendWeight: the pixel in texels, the edge
// reads either side of it and the ends of the edge searches.
precision highp float;

#include "bodies/buffer_camera.glsl"

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

invariant gl_Position;
layout(location = 0) out vec4 pixel;
layout(location = 1) out vec4 rows;
layout(location = 2) out vec4 columns;
layout(location = 3) out vec4 ends;

void main() {
  vec2 uv = vsi1_TEXCOORD0;
  vec4 texel = Camera.sBackbufferParams;
  pixel = vec4(uv, uv.x / texel.x, uv.y / texel.y);
  rows = fma(texel.xyxy, vec4(-0.25, -0.125, 1.25, -0.125), uv.xyxy);
  columns = fma(texel.xyxy, vec4(-0.125, -0.25, -0.125, 1.25), uv.xyxy);
  ends = fma(texel.xxyy, vec4(-32.0, 32.0, -32.0, 32.0),
             fma(texel.xxyy, vec4(-0.25, 1.25, -0.25, 1.25), uv.xxyy));
  gl_Position = vsi0_POSITION0;
}
