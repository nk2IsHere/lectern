#version 460 core

// S1 FX_NewDepthOfFieldPrepare (effect 55, ps 5639; post pass 39): the
// display colour and the signed circle of confusion of the pixel's depth,
// stored as coc·0.5 + 0.5 in an RGBA8 target. The exe decodes the RGBM back
// buffer and adds sZNearClip to sZRange × its linear depth; flutter_scene's
// linear depth is already the planar view depth in world units.

precision highp float;

#include <tt_dof.glsl>

uniform sampler2D input_color;
uniform sampler2D input_depth;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec3 c = clamp(texture(input_color, v_uv).rgb, 0.0, 1.0);
  float z = texture(input_depth, v_uv).r;
  float n = (min(dof.planes.x, -z) - dof.planes.y) * dof.scales.x;
  if (z + dof.planes.y >= 0.0) n = 0.0;
  float f = (max(-z, dof.planes.w) - dof.planes.z) * dof.scales.y;
  float coc = (-z - dof.planes.z >= 0.0) ? n : f;
  frag_color = vec4(c, coc * 0.5 + 0.5);
}
