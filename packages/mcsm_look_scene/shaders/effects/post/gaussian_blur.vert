#version 460 core
// The vertex stage of FX_GaussianBlur's two passes: the five taps' places
// along a row, or along a column with VERTICAL.
precision highp float;

#include "bodies/effect.glsl"
#include "bodies/buffer_camera.glsl"

layout(constant_id = 0) const float VERTICAL = 0.0;

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

invariant gl_Position;
layout(location = 0) out vec4 taps01;
layout(location = 1) out vec4 taps23;
layout(location = 2) out vec4 tap4;

void main() {
  vec2 uv = vsi1_TEXCOORD0;
  vec2 texel = FEATURE(VERTICAL) ? vec2(0.0, Camera.sBackbufferParams.y)
                                 : vec2(Camera.sBackbufferParams.x, 0.0);
  taps01 = fma(-texel.xyxy, vec4(3.5, 3.5, 1.5, 1.5), uv.xyxy);
  taps23 = vec4(uv, fma(texel, vec2(1.5), uv));
  tap4 = vec4(fma(texel, vec2(3.5), uv), 0.0, 0.0);
  gl_Position = vsi0_POSITION0;
}
