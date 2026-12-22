#version 460 core
// The parts of the scene that bloom, at half its size. A pixel blooms by its
// brightness above the threshold or by the glow of its surface. Four groups
// of texels are weighted by the inverse of their brightness, which removes
// single bright pixels that flicker.
precision highp float;
#include "Vibrant/bodies/display_values.glsl"

uniform BloomFirst {
  // xy the texel size of the scene, z 1 for a scene of display values
  vec4 texel;
  // x the threshold, y the half width of its soft start, z the share of a
  // glowing surface that blooms
  vec4 bright;
} cb0;

uniform texture2D scene; // t0
uniform sampler s0;
#define scene_S s0
uniform texture2D glow; // t1
uniform sampler s1;
#define glow_S s1
uniform texture2D glowOver; // t2
uniform sampler s2;
#define glowOver_S s2

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

vec4 group(vec2 offset) {
  vec2 at = uv.xy + offset * cb0.texel.xy;
  vec3 c = clamp(texture(sampler2D(scene, s0), at).rgb, 0.0, 64.0);
  if (cb0.texel.z > 0.5) c = toLinear(c);
  float glows = max(texture(sampler2D(glow, s1), at).x,
                    texture(sampler2D(glowOver, s2), at).x);
  float peak = max(c.r, max(c.g, c.b));
  float over = peak - cb0.bright.x;
  float soft = clamp(over + cb0.bright.y, 0.0, 2.0 * cb0.bright.y);
  soft = soft * soft / (4.0 * cb0.bright.y + 1e-5);
  float share = max(max(over, soft) / max(peak, 1e-5), glows * cb0.bright.z);
  c *= share;
  return vec4(c, 1.0) / (1.0 + max(c.r, max(c.g, c.b)));
}

void main() {
  vec4 s = group(vec2(-1.0, -1.0)) + group(vec2(1.0, -1.0)) +
           group(vec2(-1.0, 1.0)) + group(vec2(1.0, 1.0));
  color = vec4(s.rgb / s.a, 1.0);
}
