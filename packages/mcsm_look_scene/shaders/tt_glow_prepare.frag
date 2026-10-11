#version 460 core

// S1 GlowPrepare (ps 4054) at W/2: c = D(T2) (a bilinear 2×2 box of the RGBM
// texels), m = max(sat(lum − threshold)·intensity, G), L1 = E(c·m·0.5)
// into an RGBA8 target (REPORT-glow §2.3).

precision highp float;

#include <tt_glow.glsl>

uniform sampler2D rgbm_color;
uniform sampler2D glow_mask;

uniform GlowPrepareInfo {
  vec4 bloom;  // x threshold, y intensity
}
info;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec3 c = TtDecRgbm(texture(rgbm_color, v_uv));
  float lum = dot(c, vec3(0.333333));
  float m = max(clamp(lum - info.bloom.x, 0.0, 1.0) * info.bloom.y,
                texture(glow_mask, v_uv).r);
  frag_color = TtEncRgbm(c * m * 0.5);
}
