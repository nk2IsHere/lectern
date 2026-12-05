#version 460 core
// vertex post/screen_ndc.vert

// S1 CreateBufferRGBM (ps 5549): T2 = E(√C·0.25) of the display-space scene
// colour, into an RGBA8 target.

precision highp float;

#include "bodies/rgbm.glsl"

uniform texture2D scene_color;
uniform sampler s0;
#define scene_color_S s0

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec3 c = max(texture(sampler2D(scene_color, scene_color_S), v_uv).rgb, vec3(0.0));
  frag_color = TtEncRgbm(sqrt(c) * 0.25);
}
