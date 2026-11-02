#version 460 core

// S1's FX_PostColor (effect 22; ps 4076/4080/4088/4124/4073, combined as
// ps 4149; formats/telltale/visual/post.md "FX_PostColor") on the
// display-referred image after the glow composite: RGB filmic tonemap -> luminance tonemap (linear remap, or
// (c·P.x + P.y)/(lum + P.w) with POST_TONEMAP_INTENSITY, or with Type 2 the
// POST_TONEMAP_FILMIC curve on each channel, ps 4084/4100/4136) -> vignette toward
// tint × the luminance taken before the luminance tonemap -> levels; the
// RGBA8 target saturates. Constants: mcsm_look PostColor.uniforms().

precision highp float;

uniform sampler2D input_color;

uniform PostColorInfo {
  vec4 flags;         // x RGB tonemap, y tonemap, z intensity variant, w vignette
  vec4 flags2;        // x levels, y filmic (Type 2), z an 8-bit store
  vec4 tonemap;       // sTonemapParams
  vec4 toe0;          // RGB toe c0..c3 (xyz = r, g, b)
  vec4 toe1;
  vec4 toe2;
  vec4 toe3;
  vec4 sh0;           // RGB shoulder c0..c3
  vec4 sh1;
  vec4 sh2;
  vec4 sh3;
  vec4 cutoff_white;  // xyz sTonemapRGBCutoffs, w sTonemapRGBWhitePoint
  vec4 vig_tint;      // sVignetteTint
  vec4 vig;           // x start, y range, z falloff
  vec4 levels;        // x scalar, y adder, z intensity
  vec4 filmic_toe;    // POST_TONEMAP_FILMIC c5: toe c0..c3
  vec4 filmic_sh;     // shoulder c0..c3 (c5 + c6)
  vec4 filmic_cut;    // x cutoff (c9.x)
}
post;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec4 src = texture(input_color, v_uv);
  float a = src.a;
  vec3 c = src.rgb / max(a, 1e-6);
  if (post.flags.x > 0.5) {
    // ps 4088: per channel x = min(white, c); the shoulder from the cutoff up.
    vec3 x = min(vec3(post.cutoff_white.w), c);
    vec3 s = step(post.cutoff_white.xyz, x);
    vec3 c0 = mix(post.toe0.xyz, post.sh0.xyz, s);
    vec3 c1 = mix(post.toe1.xyz, post.sh1.xyz, s);
    vec3 c2 = mix(post.toe2.xyz, post.sh2.xyz, s);
    vec3 c3 = mix(post.toe3.xyz, post.sh3.xyz, s);
    c = (x * c0 + c1) / max(x * c2 + c3, vec3(1e-4));
  }
  float lum = dot(c, vec3(0.3, 0.59, 0.11));
  if (post.flags2.y > 0.5) {
    // ps 4084: per channel x = min(White, c) (c37.w); the shoulder from the
    // cutoff up; num / max(den, 1e-4).
    vec3 x = min(vec3(post.cutoff_white.w), c);
    vec3 s = step(vec3(post.filmic_cut.x), x);
    vec3 c0 = mix(vec3(post.filmic_toe.x), vec3(post.filmic_sh.x), s);
    vec3 c1 = mix(vec3(post.filmic_toe.y), vec3(post.filmic_sh.y), s);
    vec3 c2 = mix(vec3(post.filmic_toe.z), vec3(post.filmic_sh.z), s);
    vec3 c3 = mix(vec3(post.filmic_toe.w), vec3(post.filmic_sh.w), s);
    c = (x * c0 + c1) / max(x * c2 + c3, vec3(1e-4));
  } else if (post.flags.y > 0.5) {
    if (post.flags.z > 0.5) {
      c = (c * post.tonemap.x + post.tonemap.y) / (lum + post.tonemap.w);  // ps 4080
    } else {
      c = c * post.tonemap.w + post.tonemap.xyz;  // ps 4076
    }
  }
  if (post.flags.w > 0.5) {
    // ps 4124: q = uv·2 − 1, r = ½|q|², v = (start + range·sat(r^falloff))·tint.a.
    vec2 q = v_uv * 2.0 - 1.0;
    float r = 0.5 * dot(q, q);
    float p = r > 0.0 ? clamp(pow(r, post.vig.z), 0.0, 1.0) : 0.0;
    float v = (post.vig.x + post.vig.y * p) * post.vig_tint.a;
    c += v * (post.vig_tint.rgb * lum - c);
  }
  if (post.flags2.x > 0.5) {
    // ps 4073: sat(c·scalar + adder)^intensity.
    c = pow(clamp(c * post.levels.x + post.levels.y, 0.0, 1.0), vec3(post.levels.z));
  }
  vec3 o = clamp(c, 0.0, 1.0) * a;
  // Into a float display step (the glow's colour carried above 1), the
  // RGBA8 store the exe's target makes (round to nearest).
  if (post.flags2.z > 0.5) o = floor(o * 255.0 + 0.5) / 255.0;
  frag_color = vec4(o, a);
}
