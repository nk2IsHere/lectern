// The texture arrays of a pulled bucket, a table of 8 places (prismarine's
// docs/areas/render.md "Pulled passes"). A material input's layer word holds
// its layer in the low 16 bits and the place of its array in the table in the
// high 16 bits. The place is the same for every fragment of a triangle.
#ifndef PULLED_TABLE_GLSL_
#define PULLED_TABLE_GLSL_
uniform texture2DArray pulledTable0;
uniform texture2DArray pulledTable1;
uniform texture2DArray pulledTable2;
uniform texture2DArray pulledTable3;
uniform texture2DArray pulledTable4;
uniform texture2DArray pulledTable5;
uniform texture2DArray pulledTable6;
uniform texture2DArray pulledTable7;

// A texture coordinate that is the same at the three vertices of a triangle
// is that value at every fragment in exact arithmetic. The perspective
// interpolation of the GPU can put it a few ulps off. On a texel edge, a
// nearest sample then takes the texel on either side from pixel to pixel:
// Ivor's open mouth (skM1_ivor_mouthO) maps its lower lip to v = 83/128 at
// every vertex, which the RTX 4060 Ti drew as a speckle of texel rows 82 and
// 83 and the M2 Pro as row 83. A coordinate that does not change across the
// pixel's quad and lies within 1/1024 texel of a texel edge is put on the
// edge, the vertices' value. [LOCAL ep101 adv_townFair 825.27 s]
vec2 pulledTableEdge(vec2 uv, vec2 dx, vec2 dy, vec2 size) {
  vec2 t = uv * size;
  vec2 edge = floor(t + 0.5);
  bvec2 still = lessThan(abs(dx * size) + abs(dy * size), vec2(1.0 / 1024.0));
  bvec2 near = lessThan(abs(t - edge), vec2(1.0 / 1024.0));
  // A select, which leaves every other coordinate as it was, to the bit.
  return mix(uv, edge / size, bvec2(still.x && near.x, still.y && near.y));
}

#define PULLED_TABLE_CASE(place, table)                                        \
  case place: {                                                                \
    vec2 size = vec2(textureSize(sampler2DArray(table, s), 0).xy);             \
    vec3 at = vec3(pulledTableEdge(uv, dx, dy, size), layer);                  \
    return texture(sampler2DArray(table, s), at);                              \
  }

vec4 pulledTableTexel(uint word, sampler s, vec2 uv) {
  // The derivatives before the switch, where every fragment of the quad
  // takes them.
  vec2 dx = dFdx(uv), dy = dFdy(uv);
  float layer = float(word & 65535u);
  switch (word >> 16) {
    PULLED_TABLE_CASE(0u, pulledTable0)
    PULLED_TABLE_CASE(1u, pulledTable1)
    PULLED_TABLE_CASE(2u, pulledTable2)
    PULLED_TABLE_CASE(3u, pulledTable3)
    PULLED_TABLE_CASE(4u, pulledTable4)
    PULLED_TABLE_CASE(5u, pulledTable5)
    PULLED_TABLE_CASE(6u, pulledTable6)
    PULLED_TABLE_CASE(7u, pulledTable7)
  }
  return vec4(0.0);
}
#endif
