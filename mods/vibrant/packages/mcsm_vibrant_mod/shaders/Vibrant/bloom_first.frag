#version 460 core
// The parts of the scene that bloom, at half its size. A pixel blooms by the
// glow of its surface, by a bright highlight on it or by its brightness far
// above a sunlit white surface. Four groups
// of texels are weighted by the inverse of their brightness, which removes
// single bright pixels that flicker.
precision highp float;
#include "Vibrant/bodies/display_values.glsl"

uniform BloomFirst {
  // xy the texel size of the scene, z 1 for a scene of display values, w the
  // share of a highlight that blooms
  vec4 texel;
  // x the threshold, y the half width of its soft start, z the share of a
  // glowing surface that blooms, w the share of the light above the threshold
  vec4 bright;
  // x the share by which the glow keeps the white of its core
  vec4 core;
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

// The colour of a glow around a core that is near white. The core's colour
// is what its channels have over the least one. A core that ends white has a
// white glow.
vec3 halo(vec3 c) {
  vec3 own = c - 0.85 * (1.0 - cb0.core.x) * min(c.r, min(c.g, c.b));
  return own * (max(c.r, max(c.g, c.b)) / max(max(own.r, max(own.g, own.b)), 1e-5));
}

vec4 group(vec2 offset) {
  vec2 at = uv.xy + offset * cb0.texel.xy;
  vec3 c = clamp(texture(sampler2D(scene, s0), at).rgb, 0.0, 64.0);
  if (cb0.texel.z > 0.5) c = toLinear(c);
  // Only a scene of linear light has the highlights in y.
  vec2 marked = texture(sampler2D(glow, s1), at).xy;
  float glows = max(marked.x, texture(sampler2D(glowOver, s2), at).x);
  float peak = max(c.r, max(c.g, c.b));
  float over = peak - cb0.bright.x;
  float soft = clamp(over + cb0.bright.y, 0.0, 2.0 * cb0.bright.y);
  soft = soft * soft / (4.0 * cb0.bright.y + 1e-5);
  float share = max(max(over, soft) / max(peak, 1e-5) * cb0.bright.w,
                    max(glows * cb0.bright.z, marked.y * cb0.texel.w));
  c = mix(c, halo(c), min(glows * 4.0, 1.0)) * share;
  return vec4(c, 1.0) / (1.0 + max(c.r, max(c.g, c.b)));
}

void main() {
  vec4 s = group(vec2(-1.0, -1.0)) + group(vec2(1.0, -1.0)) +
           group(vec2(-1.0, 1.0)) + group(vec2(1.0, 1.0));
  color = vec4(s.rgb / s.a, 1.0);
}
