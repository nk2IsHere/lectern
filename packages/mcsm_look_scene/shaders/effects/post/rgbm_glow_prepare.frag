#version 460 core
// vertex post/screen_ndc.vert
// S1 GlowPrepare (ps 4054) at W/2: c = D(T2) (a bilinear 2×2 box of the RGBM
// texels), m = max(sat(lum − threshold)·intensity, G), L1 = E(c·m·0.5) into
// an RGBA8 target. OVER takes as G the larger of the glow mask's opaque sets
// and its alpha-path sets (mesh/glow_emissive_max), SceneGlow's MAX over
// both.
// static OVER

precision highp float;

#include "bodies/rgbm.glsl"

uniform texture2D rgbm_color;
uniform sampler s0;
#define rgbm_color_S s0
uniform texture2D glow_mask;
uniform sampler s1;
#define glow_mask_S s1
#if OVER
uniform texture2D glow_over;
uniform sampler s2;
#define glow_over_S s2
#endif

uniform GlowPrepareInfo {
  vec4 bloom;  // x threshold, y intensity
}
info;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec3 c = TtDecRgbm(texture(sampler2D(rgbm_color, rgbm_color_S), v_uv));
  float lum = dot(c, vec3(0.333333));
#if OVER
  float g = max(texture(sampler2D(glow_mask, glow_mask_S), v_uv).r,
                texture(sampler2D(glow_over, glow_over_S), v_uv).r);
  float m = max(clamp(lum - info.bloom.x, 0.0, 1.0) * info.bloom.y, g);
#else
  float m = max(clamp(lum - info.bloom.x, 0.0, 1.0) * info.bloom.y,
                texture(sampler2D(glow_mask, glow_mask_S), v_uv).r);
#endif
  frag_color = TtEncRgbm(c * m * 0.5);
}
