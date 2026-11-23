#version 460 core

// The glow mask's emissive sets (tt_glow_emissive.glsl), written as they
// draw.

precision highp float;

#include <tt_glow_emissive.glsl>

out vec4 frag_color;

void main() {
  frag_color = vec4(TtGlowEmissive());
}
