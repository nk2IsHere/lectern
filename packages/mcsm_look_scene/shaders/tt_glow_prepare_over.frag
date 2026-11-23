#version 460 core

// S1 GlowPrepare (tt_glow_prepare.frag) with G the larger of the glow mask's
// opaque sets and its alpha-path sets (tt_glow_emissive_max.frag), SceneGlow's
// MAX over both.

precision highp float;

#include <tt_glow.glsl>

uniform sampler2D rgbm_color;
uniform sampler2D glow_mask;
uniform sampler2D glow_over;

uniform GlowPrepareInfo {
  vec4 bloom;  // x threshold, y intensity
}
info;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec3 c = TtDecRgbm(texture(rgbm_color, v_uv));
  float lum = dot(c, vec3(0.333333));
  float g = max(texture(glow_mask, v_uv).r, texture(glow_over, v_uv).r);
  float m = max(clamp(lum - info.bloom.x, 0.0, 1.0) * info.bloom.y, g);
  frag_color = TtEncRgbm(c * m * 0.5);
}
