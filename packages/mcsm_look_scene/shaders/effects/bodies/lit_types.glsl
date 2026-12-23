// The values of a pixel that lit_light.glsl lights.
struct LitMaterial {
  // The side of the block, the normal of the highlights and the one of the
  // diffuse light
  vec3 side;
  vec3 normal;
  vec3 diffuseNormal;
  // The normal of the reflected sky, the one of the mirror image of the scene
  // and the place from which its ray starts, one for a texel
  vec3 mirror;
  vec3 plane;
  vec3 from;
  // The pixels on a side of that texel, 1 for one smaller than a pixel
  float wide;
  // The way in pixels to the centre of that texel
  vec2 shift;
  vec3 diffuse;
  // The reflectance at a right angle
  vec3 f0;
  float roughness;
  // The shares of the reflected sky and of the highlights that the surface
  // shows
  float polish;
  // The light of the ground that the reflection leaves out. Glass shows what
  // is bright in it and stays clear in its dark parts.
  float clear;
  vec3 gleam;
  vec3 emissive;
  float glow;
  // The colour of the light that comes through the surface, black for a
  // solid block
  vec3 through;
};

// The base texture's coordinates in texels and the way in the world along a
// texel of each direction.
struct LitGrid {
  vec2 at;
  vec2 texel;
  vec3 u;
  vec3 v;
  // The way in texels to the next pixel of each direction and the longer one
  vec2 dx;
  vec2 dy;
  float footprint;
  // The result of litTurned for this pixel
  float turned;
};

// The coordinates [uv] for the choice of a texel. A side with the edge of two
// texels stretched over it takes the upper one in every pixel. The rounding of
// the GPU would choose one of them anew in each pixel.
vec2 litUpper(vec2 uv) { return uv + 5e-7 * (abs(uv) + 0.25); }

// One over the signed area in texels of a pixel at [at] of a texture of [size]
// texels, whose neighbours are [dx] and [dy] away. Returns 0 for a side that
// has one row or one column of texels stretched over it. The GPU's rounding of
// the coordinates gives such a side a small area that differs in every pixel.
float litTurned(vec2 at, vec2 size, vec2 dx, vec2 dy) {
  float area = dx.x * dy.y - dx.y * dy.x;
  // The most that a coordinate differs from its neighbour's by rounding alone
  vec2 off = 1e-6 * (abs(at) + 0.25 * size);
  float rounding = off.x * (abs(dx.y) + abs(dy.y)) + off.y * (abs(dx.x) + abs(dy.x));
  return abs(area) > rounding ? 1.0 / area : 0.0;
}

// The way in pixels to the place [to] texels away.
vec2 litWay(LitGrid g, vec2 to) {
  return vec2(to.x * g.dy.y - to.y * g.dy.x, g.dx.x * to.y - g.dx.y * to.x) * g.turned;
}

float litNoise(vec2 cell) {
  return fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.547);
}
