#version 460 core
// The bloom in square cells of the frame, each with the mean of the bloom
// behind it. One value from the middle of a cell would flicker as a small lamp
// moves through it.
precision highp float;

uniform Cells {
  // x the pixels of the frame to a side of a cell, yz the size of a pixel in
  // texture coordinates
  vec4 cell;
} cb0;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  vec2 corner = floor(gl_FragCoord.xy);
  vec3 sum = vec3(0.0);
  for (int i = 0; i < 16; i++) {
    vec2 at = (corner + (vec2(i & 3, i >> 2) + 0.5) * 0.25) * cb0.cell.x * cb0.cell.yz;
    sum += texture(sampler2D(source, s0), min(at, 1.0)).rgb;
  }
  color = vec4(sum / 16.0, 1.0);
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
}
