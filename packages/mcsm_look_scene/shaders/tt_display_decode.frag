#version 460 core

// S1 blends in display space: the Tt materials write gamma-space colour into
// the scene buffer (premultiplied by the engine). Before tone mapping, decode
// it to linear so the resolve's sRGB encode gives back the gamma bytes. The
// clamp stands in for the exe's final saturate (lib/src/display_space.dart).

precision highp float;

uniform sampler2D input_color;

in vec2 v_uv;
out vec4 frag_color;

vec3 TtSrgbToLinear(vec3 c) {
  return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void main() {
  vec4 c = texture(input_color, v_uv);
  float a = c.a;
  vec3 g = clamp(c.rgb / max(a, 1e-6), 0.0, 1.0);
  frag_color = vec4(TtSrgbToLinear(g) * a, a);
}
