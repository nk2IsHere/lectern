#version 460 core
// A bloom level from the larger one before it with the 13 taps of Jimenez.
precision highp float;

uniform Bloom {
  // xy the texel size of the source
  vec4 texel;
} cb0;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

vec3 tap(float x, float y) {
  return texture(sampler2D(source, s0), uv.xy + vec2(x, y) * cb0.texel.xy).rgb;
}

void main() {
  vec3 inner = tap(-1.0, -1.0) + tap(1.0, -1.0) + tap(-1.0, 1.0) + tap(1.0, 1.0);
  vec3 corners = tap(-2.0, -2.0) + tap(2.0, -2.0) + tap(-2.0, 2.0) + tap(2.0, 2.0);
  vec3 sides = tap(0.0, -2.0) + tap(-2.0, 0.0) + tap(2.0, 0.0) + tap(0.0, 2.0);
  color = vec4(inner * 0.125 + corners * 0.03125 + sides * 0.0625 +
                   tap(0.0, 0.0) * 0.125,
               1.0);
}
