#version 460 core
// The colour grading both seasons end their 3D picture with (each exe's
// FX_PostColor; formats/telltale/visual/post.md "FX_PostColor"), of our own
// design over quad.vert's rectangle of the whole target: a per-channel
// tonemap of two rational segments, then one curve for all channels
// (linear, intensity-scaled or filmic), a vignette toward the tint times
// the luminance taken between the two, then the levels. The arithmetic
// follows Minecraft2.exe's order (fma where it fuses). GameApp.exe's layers
// come premultiplied and go out premultiplied, clamped and, when the glow
// carried its colour above 1 into a float target, rounded to 8 bits;
// Minecraft2.exe's take the camera's buffer-to-exposed scale and keep the
// luminance's root in alpha for the anti-aliasing's edges.
precision highp float;

uniform FramePost {
  // x the per-channel tonemap; y the curve: 0 none, 1 linear, 2 intensity,
  // 3 filmic; z the vignette; w the levels.
  vec4 flags;
  // x premultiplied in and out (GameApp.exe's layers); y the 8-bit store;
  // z alpha the luminance's root (Minecraft2.exe); w the input's scale.
  vec4 modes;
  // sTonemapParams: linear (x, y, z) + c·w; intensity (c·x + y) / (l + w).
  vec4 tonemap;
  // The per-channel curve: toe and shoulder coefficients c0..c3 (xyz the
  // channels), its cutoffs (xyz) and white point (w).
  vec4 rgbToe[4];
  vec4 rgbShoulder[4];
  vec4 rgbCutoffWhite;
  // The filmic curve, one for all channels: toe and shoulder c0..c3, its
  // cutoff (x) and white point (y).
  vec4 filmicToe;
  vec4 filmicShoulder;
  vec4 filmicCutoffWhite;
  // The vignette's tint (its alpha the strength) and its start, range and
  // falloff.
  vec4 vignetteTint;
  vec4 vignette;
  // The levels' scalar, adder and intensity.
  vec4 levels;
}
cb1;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 frag_color;

float luminance(vec3 c) { return fma(c.b, 0.11, fma(c.g, 0.59, c.r * 0.3)); }

// Two rational segments split where [at] reaches the cutoff; the shoulder's
// coefficients are added to the toe's above it.
vec3 rational(vec3 c, vec3 at, vec3 cutoff, vec3 t0, vec3 t1, vec3 t2,
              vec3 t3, vec3 s0, vec3 s1, vec3 s2, vec3 s3) {
  vec3 upper = vec3(greaterThanEqual(at, cutoff));
  vec3 d = fma(s2, upper, t2), e = fma(s3, upper, t3);
  vec3 a = fma(s0, upper, t0), b = fma(s1, upper, t1);
  return fma(c, a, b) / max(fma(c, d, e), vec3(0.0001));
}

void main() {
  vec4 src = texture(sampler2D(source, source_S), uv);
  bool premultiplied = cb1.modes.x > 0.5;
  vec3 c = premultiplied ? src.rgb / max(src.a, 1e-6) : src.rgb * cb1.modes.w;
  if (cb1.flags.x > 0.5) {
    vec3 w = min(c, vec3(cb1.rgbCutoffWhite.w));
    c = rational(w, w, cb1.rgbCutoffWhite.xyz,
                 cb1.rgbToe[0].xyz, cb1.rgbToe[1].xyz, cb1.rgbToe[2].xyz,
                 cb1.rgbToe[3].xyz, cb1.rgbShoulder[0].xyz,
                 cb1.rgbShoulder[1].xyz, cb1.rgbShoulder[2].xyz,
                 cb1.rgbShoulder[3].xyz);
  }
  float lum = luminance(c);
  int curve = int(cb1.flags.y + 0.5);
  if (curve == 3) {
    vec3 w = min(c, vec3(cb1.filmicCutoffWhite.y));
    vec4 t = cb1.filmicToe, s = cb1.filmicShoulder;
    c = rational(w, w, vec3(cb1.filmicCutoffWhite.x), vec3(t.x), vec3(t.y),
                 vec3(t.z), vec3(t.w), vec3(s.x), vec3(s.y), vec3(s.z),
                 vec3(s.w));
  } else if (curve == 2) {
    vec4 p = cb1.tonemap;
    c = (1.0 / (luminance(c) + p.w)) * fma(c, p.xxx, p.yyy);
  } else if (curve == 1) {
    vec4 p = cb1.tonemap;
    c = fma(c, p.www, p.xyz);
  }
  if (cb1.flags.z > 0.5) {
    vec2 q = fma(uv, vec2(2.0), vec2(-1.0));
    float r2 = fma(q.y, q.y, q.x * q.x);
    float v = min(exp2(log2(r2 * 0.5) * cb1.vignette.z), 1.0);
    float amount = fma(v, cb1.vignette.y, cb1.vignette.x) * cb1.vignetteTint.w;
    c = fma(vec3(amount), fma(cb1.vignetteTint.xyz, vec3(lum), -c), c);
  }
  if (cb1.flags.w > 0.5) {
    c = exp2(log2(clamp(fma(c, vec3(cb1.levels.x), vec3(cb1.levels.y)), 0.0,
                        1.0)) *
             cb1.levels.z);
  }
  if (premultiplied) {
    vec3 o = clamp(c, 0.0, 1.0) * src.a;
    if (cb1.modes.y > 0.5) o = floor(o * 255.0 + 0.5) / 255.0;
    frag_color = vec4(o, src.a);
  } else {
    frag_color = vec4(c, cb1.modes.z > 0.5 ? sqrt(luminance(c)) : 1.0);
  }
}
