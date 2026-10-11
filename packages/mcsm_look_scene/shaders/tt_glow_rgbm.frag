#version 460 core

// S1 CreateBufferRGBM (ps 5549): T2 = E(√C·0.25) of the display-space scene
// colour, into an RGBA8 target (REPORT-glow §2.2).

precision highp float;

#include <tt_glow.glsl>

uniform sampler2D scene_color;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec3 c = max(texture(scene_color, v_uv).rgb, vec3(0.0));
  frag_color = TtEncRgbm(sqrt(c) * 0.25);
}
