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

vec4 pulledTableTexel(uint word, sampler s, vec2 uv) {
  vec3 at = vec3(uv, float(word & 65535u));
  switch (word >> 16) {
    case 0u: return texture(sampler2DArray(pulledTable0, s), at);
    case 1u: return texture(sampler2DArray(pulledTable1, s), at);
    case 2u: return texture(sampler2DArray(pulledTable2, s), at);
    case 3u: return texture(sampler2DArray(pulledTable3, s), at);
    case 4u: return texture(sampler2DArray(pulledTable4, s), at);
    case 5u: return texture(sampler2DArray(pulledTable5, s), at);
    case 6u: return texture(sampler2DArray(pulledTable6, s), at);
    case 7u: return texture(sampler2DArray(pulledTable7, s), at);
  }
  return vec4(0.0);
}
#endif
