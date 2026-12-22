#version 460 core
// The grading in linear light. It adds the bloom, applies the exposure, the
// scene's vignette and the colour, then the filmic curve of Uchimura per
// channel. The alpha holds the luminance's root for the anti-aliasing.
precision highp float;
#include "Vibrant/bodies/display_values.glsl"

uniform Grade {
  // x the compensation in stops, y the share of the adaptation, z and w its
  // lowest and highest result in stops
  vec4 exposure;
  // x the log2 luminance that needs no adaptation, y the strength of the
  // bloom, z 1 for display values, w 1 to keep the range above 1
  vec4 scene;
  // The curve's contrast, the start and the length of its linear part and
  // the power of its toe
  vec4 curve;
  // x the brightest value of the curve, y the factor that brings the white
  // point to 1, z the end of the linear part, w its value there
  vec4 shoulder;
  // rgb the tint of the shadows, w the saturation
  vec4 shadows;
  // rgb the tint of the highlights, w the saturation added to dull colours
  vec4 highlights;
  // The vignette's tint, with its strength in w
  vec4 vignetteTint;
  // The vignette's start, range and falloff
  vec4 vignette;
} cb0;

uniform texture2D scene; // t0
uniform sampler s0;
#define scene_S s0
uniform texture2D bloom; // t1
uniform sampler s1;
#define bloom_S s1
uniform texture2D exposure; // t2
uniform sampler s2;
#define exposure_S s2

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

// The scene's vignette towards its tint times the luminance.
vec3 vignetted(vec3 c, vec3 weights) {
  vec2 q = uv.xy * 2.0 - 1.0;
  float corner = min(pow(max(dot(q, q) * 0.5, 1e-6), cb0.vignette.z), 1.0);
  float shade = (cb0.vignette.x + corner * cb0.vignette.y) * cb0.vignetteTint.w;
  return mix(c, cb0.vignetteTint.rgb * dot(c, weights), shade);
}

float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

vec3 filmic(vec3 x) {
  float a = cb0.curve.x, m = cb0.curve.y, end = cb0.shoulder.z;
  float peak = cb0.shoulder.x, at = cb0.shoulder.w;
  vec3 toe = m * pow(x / m, vec3(cb0.curve.w));
  vec3 line = m + a * (x - m);
  vec3 top = peak - (peak - at) * exp(-a * (x - end) / (peak - at));
  vec3 low = mix(toe, line, smoothstep(vec3(0.0), vec3(m), x));
  return mix(low, top, vec3(greaterThanEqual(x, vec3(end))));
}

void main() {
  vec3 c = max(texelFetch(sampler2D(scene, s0), ivec2(gl_FragCoord.xy), 0).rgb, 0.0);
  // The vignette of a scene of display values is made for them.
  bool display = cb0.scene.z > 0.5;
  const vec3 weights = vec3(0.3, 0.59, 0.11);
  if (display) c = toLinear(max(vignetted(c, weights), 0.0));
  c += texture(sampler2D(bloom, s1), uv.xy).rgb * cb0.scene.y;
  float adapted = texelFetch(sampler2D(exposure, s2), ivec2(0), 0).r;
  float stops = clamp((cb0.scene.x - adapted) * cb0.exposure.y,
                      cb0.exposure.z, cb0.exposure.w);
  c *= exp2(cb0.exposure.x + stops);

  if (!display) c = vignetted(c, weights);

  float l = luminance(c);
  float peak = max(c.r, max(c.g, c.b)), least = min(c.r, min(c.g, c.b));
  float dull = 1.0 - (peak - least) / max(peak, 1e-5);
  c = max(mix(vec3(l), c, cb0.shadows.w + cb0.highlights.w * dull), 0.0);
  c *= mix(cb0.shadows.rgb, cb0.highlights.rgb, l / (l + 0.18));

  c = filmic(c) * cb0.shoulder.y;
  vec3 sdr = clamp(c, 0.0, 1.0);
  if (cb0.scene.w < 0.5) c = sdr;
  if (display) {
    color = vec4(toDisplay(c), 1.0);
  } else {
    float root = sqrt(dot(sdr, weights));
    color = vec4(c, floor(root * 255.0 + 0.5) / 255.0);
  }
}
