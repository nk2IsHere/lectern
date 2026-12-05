#version 460 core
// vertex mesh/mesh_four_lights.vert
// The glow mask's emissive sets (bodies/glow_emissive.glsl), written as they
// draw.
precision highp float;

#include "bodies/glow_emissive.glsl"

out vec4 frag_color;

void main() {
  frag_color = vec4(TtGlowEmissive());
}
