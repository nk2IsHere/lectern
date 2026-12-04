#version 460 core
// The vertex stage of FX_RadialBlur: the pixel, and the pixel about the
// centre of the picture.
precision highp float;

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

invariant gl_Position;
layout(location = 0) out vec4 pixel;

void main() {
  pixel = vsi1_TEXCOORD0.xyxy + vec4(0.0, 0.0, -0.5, -0.5);
  gl_Position = vsi0_POSITION0;
}
