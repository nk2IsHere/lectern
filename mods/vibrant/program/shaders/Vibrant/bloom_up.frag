#version 460 core
// The smaller bloom level through a 3 by 3 tent. The blend of the draw adds
// it to the larger level.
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
  vec3 s = tap(0.0, 0.0) * 4.0;
  s += (tap(-1.0, 0.0) + tap(1.0, 0.0) + tap(0.0, -1.0) + tap(0.0, 1.0)) * 2.0;
  s += tap(-1.0, -1.0) + tap(1.0, -1.0) + tap(-1.0, 1.0) + tap(1.0, 1.0);
  color = vec4(s / 16.0, 1.0);
}
