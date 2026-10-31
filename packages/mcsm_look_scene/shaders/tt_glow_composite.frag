#version 460 core

// S1 glow combine (ps 4056) and PostColor at identity levels (ps 4073):
// s = D(T2) + Σ 2·Lk.rgb·Lk.a, t = q8(E(√s·0.25)), out = sat(D(t)), in
// display space; the input's alpha is kept (REPORT-glow §2.5, §2.6). When
// FX_PostColor follows, the exe hands it the unclamped D(t) (its RGBM target
// holds up to 16) and PostColor saturates: limit.x is then 16, else 1.

precision highp float;

#include <tt_glow.glsl>

uniform sampler2D input_color;
uniform sampler2D rgbm_color;
uniform sampler2D level1;
uniform sampler2D level2;
uniform sampler2D level3;
uniform sampler2D level4;

uniform CompositeInfo {
  vec4 limit;  // x: the clamp's top (1, or 16 when PostColor follows)
}
info;

in vec2 v_uv;
out vec4 frag_color;

vec3 Level(vec4 l) {
  return 2.0 * l.rgb * l.a;
}

void main() {
  vec3 s = TtDecRgbm(texture(rgbm_color, v_uv)) +
           Level(texture(level1, v_uv)) + Level(texture(level2, v_uv)) +
           Level(texture(level3, v_uv)) + Level(texture(level4, v_uv));
  vec4 t = TtQ8(TtEncRgbm(sqrt(s) * 0.25));
  frag_color = vec4(clamp(TtDecRgbm(t), 0.0, info.limit.x),
                    texture(input_color, v_uv).a);
}
