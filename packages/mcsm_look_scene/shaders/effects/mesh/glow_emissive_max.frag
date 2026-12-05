#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// The glow mask's alpha-path emissive sets (bodies/glow_emissive.glsl) under
// SceneGlow's D3DBLENDOP_MAX (formats/telltale/visual/post.md "Mask"), which
// the GPU API here lacks. The stage tests the opaque prepass's depth against
// its linear depth (LESSEQUAL, no depth write), and the largest g of a pixel
// wins the pass's own depth test as depth 1 − g.
precision highp float;

#include "bodies/glow_emissive.glsl"

uniform texture2D linear_depth;
uniform sampler s2;
#define linear_depth_S s2

uniform GlowMaxInfo {
  // xyz: the camera's forward (the linear depth's axis).
  vec4 forward;
}
max_info;

out vec4 frag_color;

void main() {
  float scene = texelFetch(linear_depth, ivec2(gl_FragCoord.xy), 0).r;
  float depth = -dot(v_viewvector, max_info.forward.xyz);
  // The prepass's own surfaces pass at their depth, float rounding apart.
  if (depth > scene + 1e-4 * max(scene, 1.0)) {
    discard;
  }
  float g = TtGlowEmissive();
  gl_FragDepth = 1.0 - clamp(g, 0.0, 1.0);
  frag_color = vec4(g);
}
