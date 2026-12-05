#version 460 core
// vertex post/screen_ndc.vert

// S1 GaussianBlur (effect 17, ps 4061), one direction: the raw RGBA channels
// (RGBM rgb and multiplier, no decode) at 1/16, 1/4, 3/8, 1/4, 1/16 over
// ±1.5/±3.5 DESTINATION texels. RGBA16F targets.

precision highp float;

uniform texture2D source_level;
uniform sampler s0;
#define source_level_S s0

uniform GlowBlurInfo {
  vec4 step;  // xy: one destination texel along the blur, in uv
}
info;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec2 d = info.step.xy;
  frag_color = 0.0625 * texture(sampler2D(source_level, source_level_S), v_uv - 3.5 * d) +
               0.25 * texture(sampler2D(source_level, source_level_S), v_uv - 1.5 * d) +
               0.375 * texture(sampler2D(source_level, source_level_S), v_uv) +
               0.25 * texture(sampler2D(source_level, source_level_S), v_uv + 1.5 * d) +
               0.0625 * texture(sampler2D(source_level, source_level_S), v_uv + 3.5 * d);
}
