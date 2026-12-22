#version 460 core
// The scene with the look, before the scene's own grading. It adds the bloom
// and applies the exposure in linear light. The filmic curve of Uchimura can
// shape the brightness with the hue kept.
precision highp float;
#include "Vibrant/bodies/display_values.glsl"

uniform Compose {
  // x the correction in stops, y the share of the adaptation, z and w its
  // lowest and highest result in stops
  vec4 exposure;
  // x the log2 luminance that needs no adaptation, y the strength of the
  // bloom, z 1 for display values
  vec4 scene;
  // The curve's contrast, the start and the length of its linear part and
  // the power of its toe
  vec4 curve;
  // x the strength of the curve, y the factor that keeps a middle grey, z the
  // end of the linear part, w its value there
  vec4 shoulder;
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

float filmic(float x) {
  float a = cb0.curve.x, m = cb0.curve.y, end = cb0.shoulder.z, at = cb0.shoulder.w;
  if (x >= end) return 1.0 - (1.0 - at) * exp(-a * (x - end) / (1.0 - at));
  float line = m + a * (x - m);
  return mix(m * pow(x / m, cb0.curve.w), line, smoothstep(0.0, m, x));
}

void main() {
  vec3 c = max(texelFetch(sampler2D(scene, s0), ivec2(gl_FragCoord.xy), 0).rgb, 0.0);
  bool display = cb0.scene.z > 0.5;
  if (display) c = toLinear(c);
  c += texture(sampler2D(bloom, s1), uv.xy).rgb * cb0.scene.y;
  float adapted = texelFetch(sampler2D(exposure, s2), ivec2(0), 0).r;
  float stops = clamp((cb0.scene.x - adapted) * cb0.exposure.y,
                      cb0.exposure.z, cb0.exposure.w);
  c *= exp2(cb0.exposure.x + stops);
  if (cb0.shoulder.x > 0.0) {
    float l = max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-5);
    c *= mix(1.0, filmic(l) * cb0.shoulder.y / l, cb0.shoulder.x);
  }
  color = vec4(display ? toDisplay(c) : c, 1.0);
}
