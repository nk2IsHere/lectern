#version 460
// Reads a storage buffer of u32 words back through an RGBA8 target: pixel
// (x, y) of a 64-wide target shows byte (y · 64 + x) of the words (little
// endian) in red, with alpha 1 so no premultiplication touches it.
layout(std430) readonly buffer Words {
  uint words[];
} words;

uniform Count {
  uvec4 count;
} count;

out vec4 frag_color;

void main() {
  uint i = uint(gl_FragCoord.y) * 64u + uint(gl_FragCoord.x);
  uint w = i / 4u < count.count.x ? words.words[i / 4u] : 0u;
  frag_color = vec4(float((w >> (8u * (i % 4u))) & 255u) / 255.0, 0.0, 0.0, 1.0);
}
