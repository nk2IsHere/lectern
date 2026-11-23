#version 460 core

// The glow mask's alpha-path emissive sets (tt_glow_emissive.glsl) under
// SceneGlow's D3DBLENDOP_MAX (formats/telltale/visual/post.md "Mask"), which
// the GPU API here lacks: the opaque prepass's depth test is made here
// against its linear depth (LESSEQUAL, no depth write), and the largest g of
// a pixel wins the pass's own depth test as depth 1 − g.

precision highp float;

#include <tt_glow_emissive.glsl>

uniform sampler2D linear_depth;

uniform GlowMaxInfo {
  // xyz: the camera's forward (the linear depth's axis).
  vec4 forward;
}
max_info;

out vec4 frag_color;

void main() {
  float scene = texelFetch(linear_depth, ivec2(gl_FragCoord.xy), 0).r;
  float depth = -dot(v_viewvector, max_info.forward.xyz);
  // The prepass's own surfaces pass at their depth (float rounding apart).
  if (depth > scene + 1e-4 * max(scene, 1.0)) {
    discard;
  }
  float g = TtGlowEmissive();
  gl_FragDepth = 1.0 - clamp(g, 0.0, 1.0);
  frag_color = vec4(g);
}
