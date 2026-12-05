#version 460 core
// vertex post/screen_ndc.vert

// S1 glow combine (ps 4056) and PostColor at identity levels (ps 4073):
// s = D(T2) + Σ 2·Lk.rgb·Lk.a, t = q8(E(√s·0.25)), out = sat(D(t)), in
// display space; the input's alpha is kept. When
// FX_PostColor follows, the exe hands it the unclamped D(t) (its RGBM target
// holds up to 16) and PostColor saturates: limit.x is then 16, else 1.

precision highp float;

#include "bodies/rgbm.glsl"

uniform texture2D input_color;
uniform sampler s0;
#define input_color_S s0
uniform texture2D rgbm_color;
uniform sampler s1;
#define rgbm_color_S s1
uniform texture2D level1;
uniform sampler s2;
#define level1_S s2
uniform texture2D level2;
uniform sampler s3;
#define level2_S s3
uniform texture2D level3;
uniform sampler s4;
#define level3_S s4
uniform texture2D level4;
uniform sampler s5;
#define level4_S s5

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
  vec3 s = TtDecRgbm(texture(sampler2D(rgbm_color, rgbm_color_S), v_uv)) +
           Level(texture(sampler2D(level1, level1_S), v_uv)) + Level(texture(sampler2D(level2, level2_S), v_uv)) +
           Level(texture(sampler2D(level3, level3_S), v_uv)) + Level(texture(sampler2D(level4, level4_S), v_uv));
  vec4 t = TtQ8(TtEncRgbm(sqrt(s) * 0.25));
  frag_color = vec4(clamp(TtDecRgbm(t), 0.0, info.limit.x),
                    texture(sampler2D(input_color, input_color_S), v_uv).a);
}
