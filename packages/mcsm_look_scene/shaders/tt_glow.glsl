// S1's glow chain, shared maths (research/2026-10-11/sp3g/REPORT-glow.txt
// §2, §5.1). RGBM8: a = ceil(255·sat(max(v, 1e-6)))/255, stored (v/a, a);
// decoded (rgb·a·4)², range 0..16.

vec4 TtEncRgbm(vec3 v) {
  float a = ceil(255.0 * clamp(max(max(v.r, v.g), max(v.b, 1e-6)), 0.0, 1.0)) /
            255.0;
  return vec4(v / a, a);
}

vec3 TtDecRgbm(vec4 t) {
  vec3 x = t.rgb * t.a * 4.0;
  return x * x;
}

// A UNORM8 store (round to nearest), for values the chain quantises without
// an 8-bit target.
vec4 TtQ8(vec4 v) {
  return floor(clamp(v, 0.0, 1.0) * 255.0 + 0.5) / 255.0;
}
