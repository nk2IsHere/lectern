#version 460 core
// The colour grading both seasons end their 3D picture with (each exe's
// FX_PostColor; formats/telltale/visual/post.md "FX_PostColor"), of our own
// design over quad.vert's whole-target rectangle: a per-channel tonemap of
// two rational segments, one curve for all channels (linear, intensity or
// filmic), a vignette toward the tint times the luminance taken between
// them, then the levels, in Minecraft2.exe's order (fma where it fuses).
// GameApp.exe's layers come and go premultiplied, clamped, rounded to 8
// bits when the glow carried its colour above 1 into a float target.
// Minecraft2.exe's take the camera's exposure scale, composite the depth
// of field's layers first, blend a radial blur in after the vignette and
// keep the luminance's root in alpha for the anti-aliasing's edges.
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
  // channels), its cutoffs (xyz) and white point (w). With stages.z the w of
  // rgbToe[0..2] is each channel's slope at the white point.
  vec4 rgbToe[4];
  vec4 rgbShoulder[4];
  vec4 rgbCutoffWhite;
  // The filmic curve, one for all channels: toe and shoulder c0..c3, its
  // cutoff (x), white point (y) and, with stages.z, its slope there (z).
  vec4 filmicToe;
  vec4 filmicShoulder;
  vec4 filmicCutoffWhite;
  // The vignette's tint (its alpha the strength) and its start, range and
  // falloff.
  vec4 vignetteTint;
  vec4 vignette;
  // The levels' scalar, adder and intensity.
  vec4 levels;
  // x the depth of field's composite: 0 none, 1 its layers as sampled, 2
  // through a B-spline bicubic (medium quality), 3 GameApp.exe's composite,
  // whose wide far layer is in radialInput; y the radial blur; z the
  // extended range, without the clip at 1; w the share of the curves and the
  // vignette that a look's own grading replaces. Its other values are the w
  // of levels (the factor of the light), of vignette (the saturation), of
  // rgbToe[3] (the contrast), of rgbShoulder[0] (the brightness from which
  // it bends towards white) and of rgbShoulder[1..3] (the light of black).
  vec4 stages;
  // The depth of field's far radius rescale, far and near maxima and the
  // near layer's coverage boost.
  vec4 dof;
  // The radial blur's inner radius, one over its ramp, its intensity and
  // its input's scale.
  vec4 radial;
}
cb1;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0
// The depth of field's stored circle of confusion (w), its far and near
// layers, and the radial blur's zoom-blurred copy; the source where unused.
uniform texture2D dofStored;
uniform sampler s1;
#define dofStored_S s1
uniform texture2D dofFar;
uniform sampler s2;
#define dofFar_S s2
uniform texture2D dofNear;
uniform sampler s3;
#define dofNear_S s3
uniform texture2D radialInput;
uniform sampler s4;
#define radialInput_S s4
#define SAMPLE(name, at) texture(sampler2D(name, name##_S), at)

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

// A B-spline bicubic in four bilinear taps of a [size] texture.
struct Bicubic {
  vec2 near, far, nearWeight, farWeight;
};
Bicubic bicubic(vec2 at, vec2 size) {
  vec2 base = floor(at * size - 0.5);
  vec2 f = at * size - (base + 0.5);
  vec2 f2 = f * f;
  vec2 w0 = f2 - (f * f2 + f) * 0.5;
  vec2 w1 = f * f2 * 1.5 - f2 * 2.5 + 1.0;
  vec2 w3 = (f * f2 - f2) * 0.5;
  Bicubic b;
  b.nearWeight = w1 + w0;
  b.farWeight = 1.0 - w0 - w1;
  b.near = (base + w1 / b.nearWeight - 0.5) / size;
  b.far = (base + w3 / b.farWeight + 1.5) / size;
  return b;
}
#define BICUBIC(name, b) \
  (SAMPLE(name, b.near) * (b.nearWeight.x * b.nearWeight.y) + \
   SAMPLE(name, vec2(b.far.x, b.near.y)) * (b.farWeight.x * b.nearWeight.y) + \
   SAMPLE(name, vec2(b.near.x, b.far.y)) * (b.nearWeight.x * b.farWeight.y) + \
   SAMPLE(name, b.far) * (b.farWeight.x * b.farWeight.y))

// The depth of field's near and far layers over [scene] by the pixel's
// stored circle of confusion (Minecraft2.exe's composite).
vec3 depthOfField(vec3 scene) {
  float stored = SAMPLE(dofStored, uv).w;
  vec3 far;
  vec4 near;
  if (cb1.stages.x > 1.5) {
    Bicubic f = bicubic(uv, vec2(textureSize(sampler2D(dofFar, dofFar_S), 0)));
    far = BICUBIC(dofFar, f).rgb;
    Bicubic n = bicubic(uv, vec2(textureSize(sampler2D(dofNear, dofNear_S), 0)));
    near = BICUBIC(dofNear, n);
  } else {
    far = SAMPLE(dofFar, uv).rgb;
    near = SAMPLE(dofNear, uv);
  }
  float confusion = stored * 2.0 - 1.0;
  float amount = confusion < 0.0
      ? clamp(confusion * cb1.dof.x, -1.0, 1.0) * min(cb1.dof.y, 0.05) * 20.0
      : confusion * min(cb1.dof.z, 0.05) * 20.0;
  amount = clamp(amount + amount, -1.0, 1.0);
  float cover = clamp(near.a * cb1.dof.w, 0.0, 1.0) * min(cb1.dof.z, 0.05);
  vec3 layer = near.rgb * (cover * 20.0 / max(near.a, 0.001));
  layer += (1.0 - cb1.dof.z) * max(amount, 0.0) * (scene * near.a - layer);
  return (abs(amount) * (far - scene) + scene) * (1.0 - cover * 20.0) + layer;
}

// GameApp.exe's composite of the depth of field over [scene], as
// post/dof_composite draws it in a pass of its own.
vec3 gameAppDepthOfField(vec3 scene) {
  float stored = SAMPLE(dofStored, uv).w * 2.0 - 1.0;
  float amount = clamp(2.0 * stored * (stored >= 0.0 ? 1.0 : cb1.dof.x), -1.0, 1.0);
  if (amount > 0.1) amount = min(1.5 * amount, 1.0);
  float wide = cb1.dof.y > 0.5 ? 2.0 * (cb1.dof.y - 0.5) : 0.0;
  vec3 far = SAMPLE(dofFar, uv).rgb;
  far += wide * (SAMPLE(radialInput, uv).rgb - far);
  vec3 c = scene + (2.0 * min(cb1.dof.y, 0.5) * abs(amount)) * (far - scene);
  vec4 near = SAMPLE(dofNear, uv);
  float cover = clamp(near.a * cb1.dof.w, 0.0, 1.0);
  c = c * (1.0 - cover) + near.rgb * (near.a >= 0.001 ? 1.0 / near.a : 1000.0) * cover;
  return c + (1.0 - cb1.dof.z) * cover * (scene - c);
}

// The grading of a build-time mod's look (mcsm_look's look_grade.dart). It
// bends bright light towards white, mostly per channel, so that a hot orange
// turns yellow as a flame does. On the brightness alone it would turn pink.
vec3 lookBend(vec3 x, float bend, bool hdr) {
  float room = 1.0 - bend;
  vec3 bent = mix(x, bend + room * (1.0 - exp((bend - x) / room)), greaterThan(x, vec3(bend)));
  // The extended range has the white of a wall where the SDR picture has it.
  // What is brighter than that wall, a lamp or the sun on metal, goes on above
  // white, at last with the slope of the light itself.
  vec3 over = hdr ? max(x - 1.0, 0.0) : vec3(0.0);
  return bent + over * over / (over + 1.5);
}

vec3 lookGrade(vec3 c, bool display, bool hdr) {
  c = max(c, 0.0);
  if (display) {
    c = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), greaterThan(c, vec3(0.04045)));
  }
  c *= cb1.levels.w;
  float l = max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-5);
  float t = 0.18 * pow(l / 0.18, cb1.rgbToe[3].w);
  float bend = cb1.rgbShoulder[0].w, most = hdr ? 16.0 : 1.0;
  // More colour is for dull ones. A pure one would lose its weakest channels,
  // which turns a bright teal lamp green. The even share of a bright pure
  // colour would add white to it, which turns red pink.
  float strong = max(c.r, max(c.g, c.b));
  float pure = (strong - min(c.r, min(c.g, c.b))) / max(strong, 1e-5);
  pure *= pure * pure;
  float more = cb1.vignette.w > 1.0 ? mix(cb1.vignette.w, 1.0, pure) : cb1.vignette.w;
  c = max(mix(vec3(t), c * (t / l), more), 0.0);
  float white = lookBend(vec3(t), bend, hdr).x;
  vec3 even = c * (white / t);
  float top = max(even.r, max(even.g, even.b));
  if (top > most) even = mix(vec3(white), even, (most - white) / (top - white));
  c = mix(even, lookBend(c, bend, hdr), mix(0.88, 1.0, pure));
  vec3 lift = vec3(cb1.rgbShoulder[1].w, cb1.rgbShoulder[2].w, cb1.rgbShoulder[3].w);
  c = lift + c * (1.0 - lift);
  if (display) {
    c = mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, greaterThan(c, vec3(0.0031308)));
  }
  return c;
}

void main() {
  vec4 src = SAMPLE(source, uv);
  // Without the clip the curves go on above their white point on a straight
  // line with their slope there, and the levels lose their upper clamp.
  bool hdr = cb1.stages.z > 0.5;
  bool premultiplied = cb1.modes.x > 0.5;
  vec3 c = premultiplied ? src.rgb / max(src.a, 1e-6) : src.rgb * cb1.modes.w;
  if (cb1.stages.x > 2.5) {
    c = gameAppDepthOfField(max(c, 0.0));
  } else if (cb1.stages.x > 0.5) {
    c = depthOfField(c);
  }
  vec3 ungraded = c;
  if (cb1.flags.x > 0.5) {
    vec3 w = min(c, vec3(cb1.rgbCutoffWhite.w));
    vec3 above = c - w;
    c = rational(w, w, cb1.rgbCutoffWhite.xyz,
                 cb1.rgbToe[0].xyz, cb1.rgbToe[1].xyz, cb1.rgbToe[2].xyz,
                 cb1.rgbToe[3].xyz, cb1.rgbShoulder[0].xyz,
                 cb1.rgbShoulder[1].xyz, cb1.rgbShoulder[2].xyz,
                 cb1.rgbShoulder[3].xyz);
    if (hdr) {
      c += above * vec3(cb1.rgbToe[0].w, cb1.rgbToe[1].w, cb1.rgbToe[2].w);
    }
  }
  float lum = luminance(c);
  int curve = int(cb1.flags.y + 0.5);
  if (curve == 3) {
    vec3 w = min(c, vec3(cb1.filmicCutoffWhite.y));
    vec3 above = c - w;
    vec4 t = cb1.filmicToe, s = cb1.filmicShoulder;
    c = rational(w, w, vec3(cb1.filmicCutoffWhite.x), vec3(t.x), vec3(t.y),
                 vec3(t.z), vec3(t.w), vec3(s.x), vec3(s.y), vec3(s.z),
                 vec3(s.w));
    if (hdr) c += above * cb1.filmicCutoffWhite.z;
  } else if (curve == 2) {
    vec4 p = cb1.tonemap;
    c = (1.0 / (luminance(c) + p.w)) * fma(c, p.xxx, p.yyy);
  } else if (curve == 1) {
    vec4 p = cb1.tonemap;
    c = fma(c, p.www, p.xyz);
  }
  vec2 q = fma(uv, vec2(2.0), vec2(-1.0));
  float r2 = fma(q.y, q.y, q.x * q.x);
  if (cb1.flags.z > 0.5) {
    float v = min(exp2(log2(r2 * 0.5) * cb1.vignette.z), 1.0);
    float amount = fma(v, cb1.vignette.y, cb1.vignette.x) * cb1.vignetteTint.w;
    c = fma(vec3(amount), fma(cb1.vignetteTint.xyz, vec3(lum), -c), c);
  }
  if (cb1.stages.w > 0.0) {
    c = mix(c, lookGrade(ungraded, premultiplied, hdr), cb1.stages.w);
  }
  if (cb1.stages.y > 0.5) {
    float blur = clamp((sqrt(r2) - cb1.radial.x) * cb1.radial.y, 0.0, 1.0) *
                 cb1.radial.z;
    c = fma(vec3(blur),
            fma(SAMPLE(radialInput, uv).rgb, vec3(cb1.radial.w), -c), c);
  }
  if (cb1.flags.w > 0.5) {
    vec3 l = max(fma(c, vec3(cb1.levels.x), vec3(cb1.levels.y)), 0.0);
    c = exp2(log2(hdr ? l : min(l, 1.0)) * cb1.levels.z);
  }
  if (hdr) {
    // The edges of the anti-aliasing come from the picture as SDR shows it.
    vec3 sdr = clamp(c, 0.0, 1.0);
    float root = floor(sqrt(luminance(sdr)) * 255.0 + 0.5) / 255.0;
    c = max(c, 0.0);
    frag_color = premultiplied ? vec4(c * src.a, src.a)
                               : vec4(c, cb1.modes.z > 0.5 ? root : 1.0);
  } else if (premultiplied) {
    vec3 o = clamp(c, 0.0, 1.0) * src.a;
    if (cb1.modes.y > 0.5) o = floor(o * 255.0 + 0.5) / 255.0;
    frag_color = vec4(o, src.a);
  } else {
    frag_color = vec4(c, cb1.modes.z > 0.5 ? sqrt(luminance(c)) : 1.0);
  }
}
