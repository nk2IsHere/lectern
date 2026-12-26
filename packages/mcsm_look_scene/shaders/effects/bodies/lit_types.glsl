#include "bodies/half.glsl"

// The values of a pixel that lit_light.glsl lights.
struct LitMaterial {
  // The side of the block, the normal of the highlights and the one of the
  // diffuse light
  half3 side;
  half3 normal;
  half3 diffuseNormal;
  // The normal of the reflected sky, the one of the mirror image of the scene
  // and the place from which its ray starts, one for a texel
  half3 mirror;
  half3 plane;
  vec3 from;
  // The pixels on a side of that texel, 1 for one smaller than a pixel
  float wide;
  // The way in pixels to the centre of that texel
  vec2 shift;
  half3 diffuse;
  // The reflectance at a right angle
  half3 f0;
  half1 roughness;
  // The shares of the reflected sky and of the highlights that the surface
  // shows
  half1 polish;
  // The light of the ground that the reflection leaves out. Glass shows what
  // is bright in it and stays clear in its dark parts.
  half1 clear;
  half3 gleam;
  half3 emissive;
  half1 glow;
  // The colour of the light that comes through the surface, black for a
  // solid block
  half3 through;
};

// The base texture's coordinates in texels and the way in the world along a
// texel of each direction.
struct LitGrid {
  vec2 at;
  vec2 texel;
  half3 u;
  half3 v;
  // The way in texels to the next pixel of each direction and the longer one
  half2 dx;
  half2 dy;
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

// The grid of a texture of [size] texels with the coordinates [uv] at the place
// [p]. Its origin is the camera where the stage has such a place. A pixel is so
// small a step in the world that the rounding of a place far from the origin
// moves the middle of a texel by half a millimetre.
LitGrid litGridAt(vec2 uv, vec2 size, vec3 p) {
  LitGrid g;
  g.texel = 1.0 / size;
  g.at = litUpper(uv) * size;
  vec2 dx = dFdx(g.at), dy = dFdy(g.at);
  g.turned = litTurned(g.at, size, dx, dy);
  g.dx = half2(dx);
  g.dy = half2(dy);
  vec3 px = dFdx(p), py = dFdy(p);
  g.u = half3((px * dy.y - py * dx.y) * g.turned);
  g.v = half3((py * dx.x - px * dy.x) * g.turned);
  g.footprint = max(length(dx), length(dy));
  return g;
}

// The way in texels to the middle of the texel, which gives all of its pixels
// one place. It ends where a texel gets smaller than a pixel.
vec2 litToMiddle(LitGrid g) {
  return (floor(g.at) + 0.5 - g.at) * (1.0 - smoothstep(0.7, 1.4, g.footprint));
}

// The place in the world [to] texels away.
vec3 litTexelAt(LitGrid g, vec3 p, vec2 to) { return p + g.u * to.x + g.v * to.y; }

// Eight places in a texel around its middle, each in a row and a column of its
// own. The share of them in a shadow is that of the texel. It changes evenly
// when the edge of the shadow moves over the texel.
const int LIT_PARTS = 8;
vec2 litPart(int i) { return (vec2(float(i), float((i * 3 + 1) & 7)) - 3.5) / 8.0; }

// The places in texels of a baked map from which [litHardLight] takes the light.
const vec2 LIT_AROUND[9] = vec2[9](vec2(0.0), vec2(1.25, 0.0), vec2(-1.25, 0.0), vec2(0.0, 1.25), vec2(0.0, -1.25),
                                   vec2(0.9, 0.9), vec2(-0.9, 0.9), vec2(0.9, -0.9), vec2(-0.9, -0.9));

// The first of the lights [light] with hard edges in the place of soft shadows,
// which the blend between the texels of a baked map makes up to a block wide.
// A place takes the darker or the brighter light around it by the side of their
// middle on which it is. A place of an even slope is in the middle and keeps its
// own. In [hue] is the mean of the places on its side, as the colours of the map
// have the noise of their compression.
half3 litHardLight(half3 light[9], out half3 hue) {
  const half3 grey = half3(0.3, 0.59, 0.11);
  half3 dark = light[0], bright = light[0];
  half1 here = dot(light[0], grey), least = here, most = here;
  for (int i = 1; i < 9; i++) {
    half1 l = dot(light[i], grey);
    if (l < least) {
      least = l;
      dark = light[i];
    }
    if (l > most) {
      most = l;
      bright = light[i];
    }
  }
  float range = most - least;
  half1 edge = half1(smoothstep(0.15, 0.4, range / max(most, 0.0001)));
  half1 side = half1(smoothstep(0.4, 0.6, (here - least) / max(range, 0.0001)));
  hue = half3(0.0);
  for (int i = 0; i < 9; i++) {
    float l = (dot(light[i], grey) - least) / max(range, 0.0001);
    hue += half3(light[i] * mix(1.0, 1.0 - abs(step(0.5, l) - side), edge));
  }
  return mix(light[0], mix(dark, bright, side), edge);
}

float litNoise(vec2 cell) {
  return fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.547);
}
