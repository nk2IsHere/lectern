#version 460 core
// The full-screen quad of the post passes, the builder's screen quad with
// its position and texture coordinates passed through.
precision highp float;

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

invariant gl_Position;
layout(location = 0) out vec4 uv;

void main() {
  gl_Position = vsi0_POSITION0;
  uv = vec4(vsi1_TEXCOORD0, 0.0, 0.0);
}
