#version 460 core
// vertex post/smaa_weights.vert
// FX_SMAA_BlendWeight of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"

uniform texture2D Sampler_sSMAAAreaLookup;
uniform texture2D Sampler_sSMAASearchLookup;
uniform texture2D Sampler_sPostInput0;
uniform sampler s0;
uniform sampler s1;
uniform sampler s2;
#define Sampler_sSMAAAreaLookup_S s0
#define Sampler_sSMAASearchLookup_S s1
#define Sampler_sPostInput0_S s2

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 1) in vec4 in1;
#define IN_TEXCOORD2 in1
layout(location = 2) in vec4 in2;
#define IN_TEXCOORD3 in2
layout(location = 3) in vec4 in3;
#define IN_TEXCOORD4 in3
layout(location = 0) out vec4 o0;

// SMAA's blending weights, with diagonal patterns: Jimenez et al., at this
// game's search length, with its area and search lookups.
#define M Camera.sBackbufferParams.xy
#define EDGE(uv) SAMPLE_LOD(Sampler_sPostInput0, uv)
#define AREA(uv) SAMPLE_LOD(Sampler_sSMAAAreaLookup, uv).xy
#define SEARCH(uv) SAMPLE_LOD(Sampler_sSMAASearchLookup, uv).x

const vec2 AREA_SCALE = vec2(0.00625, 0.0017857143);

vec2 diagonalArea(vec2 ends, vec2 distances) {
  vec2 mask = vec2(greaterThanEqual(vec2(7.0), distances));
  vec2 at = (ends * mask) * 20.0 + distances;
  return AREA(at * AREA_SCALE + vec2(0.503125, 0.00089285715));
}

// Both diagonals, each searched from this pixel both ways.
vec2 diagonals(vec2 uv, float left) {
  vec2 weights = vec2(0.0);

  vec2 at = M * vec2(-1.0, 1.0) + uv;
  float a = 0.0, last = 0.0;
  for (; a < 8.0; a += 1.0) {
    vec2 e = EDGE(at).xy;
    last = e.y;
    if (e.x + e.y < 1.9) break;
    at = M * vec2(-1.0, 1.0) + at;
  }
  a = left > 0.0 ? a + (last > 0.9 ? 1.0 : 0.0) : 0.0;
  at = M * vec2(1.0, -1.0) + uv;
  float b = 0.0;
  for (; b < 8.0; b += 1.0) {
    vec2 e = EDGE(at).xy;
    if (e.x + e.y < 1.9) break;
    at = M * vec2(1.0, -1.0) + at;
  }
  if (a + b > 2.0) {
    vec4 c = vec4(-a, a, b, -b) * M.xyxy + uv.xyxy;
    float x0 = EDGE(c.xy - vec2(M.x, 0.0)).y, x1 = EDGE(c.zw + vec2(M.x, 0.0)).y;
    float y0 = EDGE(c.xy).x, y1 = EDGE(M * vec2(1.0, -1.0) + c.zw).x;
    weights = diagonalArea(vec2(x0, x1) * 2.0 + vec2(y0, y1), vec2(a, b));
  }

  at = uv - M;
  a = 0.0;
  for (; a < 8.0; a += 1.0) {
    float s = EDGE(at).y + EDGE(M * vec2(1.0, 0.0) + at).x;
    if (s < 1.9) break;
    at -= M;
  }
  float right = EDGE(M * vec2(1.0, 0.0) + uv).x;
  at = uv + M;
  b = 0.0;
  last = 0.0;
  for (; b < 8.0; b += 1.0) {
    float y = EDGE(at).y;
    last = y;
    if (y + EDGE(M * vec2(1.0, 0.0) + at).x < 1.9) break;
    at += M;
  }
  b = right > 0.0 ? b + (last > 0.9 ? 1.0 : 0.0) : 0.0;
  if (a + b > 2.0) {
    vec2 c0 = uv - a * M, c1 = uv + b * M;
    vec2 end = EDGE(M * vec2(1.0, 0.0) + c1).yx;
    vec2 ends = vec2(EDGE(c0 - vec2(M.x, 0.0)).y, end.x) * 2.0
              + vec2(EDGE(c0 - vec2(0.0, M.y)).x, end.y);
    weights += diagonalArea(ends, vec2(a, b)).yx;
  }
  return weights;
}

// Along one axis: the edge's two ends, the area for its shape, and its corners.
vec2 orthogonalArea(vec2 crossing, vec2 distances) {
  vec2 at = roundEven(crossing * 4.0) * 16.0 + sqrt(abs(distances));
  return AREA(at * AREA_SCALE + vec2(0.003125, 0.00089285715));
}

vec2 horizontal(vec2 uv) {
  vec2 at = IN_TEXCOORD2.xy;
  vec2 e = vec2(0.0, 1.0);
  float x = 0.0;
  while (IN_TEXCOORD4.x < at.x && e.y > 0.8281 && x == 0.0) {
    e = EDGE(at).xy;
    x = e.x;
    at.x -= M.x * 2.0;
  }
  float left = -SEARCH(vec2(x * 0.5, e.y)) * M.x * 255.0 + (M.x * 3.25 + at.x);
  float crossLeft = EDGE(vec2(left, IN_TEXCOORD3.y)).x;

  at = IN_TEXCOORD2.zw;
  e = vec2(0.0, 1.0);
  x = 0.0;
  while (at.x < IN_TEXCOORD4.y && e.y > 0.8281 && x == 0.0) {
    e = EDGE(at).xy;
    x = e.x;
    at.x += M.x * 2.0;
  }
  float right = SEARCH(vec2(x * 0.5 + 0.5, e.y)) * M.x * 255.0 + (M.x * -3.0 + (at.x - M.x * 0.25));
  vec2 d = vec2(left, right) / M.x - IN_TEXCOORD0.z;
  float crossRight = EDGE(vec2(right + M.x, IN_TEXCOORD3.y)).x;
  vec2 area = orthogonalArea(vec2(crossLeft, crossRight), d);

  vec4 c = vec4(d.x * M.x, 0.0, d.y * M.x, 0.0) + uv.xyxy;
  bool leftNearer = abs(d.x) < abs(d.y);
  vec2 near = vec2(EDGE(c.xy + vec2(0.0, M.y)).x, EDGE(c.xy - vec2(0.0, M.y * 2.0)).x);
  vec2 first = clamp(1.25 - near, 0.0, 1.0) * area;
  vec2 kept = leftNearer ? first : area;
  vec2 far = vec2(EDGE(c.zw + M).x, EDGE(M * vec2(1.0, -2.0) + c.zw).x);
  vec2 second = kept * clamp(1.25 - far, 0.0, 1.0);
  return leftNearer ? first : second;
}

vec2 vertical(vec2 uv) {
  vec2 at = IN_TEXCOORD3.xy;
  vec2 e = vec2(0.0, 1.0);
  float y = 0.0;
  while (IN_TEXCOORD4.z < at.y && e.y > 0.8281 && y == 0.0) {
    e = EDGE(at).yx;
    y = e.x;
    at.y -= M.y * 2.0;
  }
  float top = -SEARCH(vec2(y * 0.5, e.y)) * M.y * 255.0 + (M.y * 3.25 + at.y);
  float crossTop = EDGE(vec2(IN_TEXCOORD2.x, top)).y;

  at = IN_TEXCOORD3.zw;
  e = vec2(0.0, 1.0);
  y = 0.0;
  while (at.y < IN_TEXCOORD4.w && e.y > 0.8281 && y == 0.0) {
    e = EDGE(at).yx;
    y = e.x;
    at.y += M.y * 2.0;
  }
  float bottom = SEARCH(vec2(y * 0.5 + 0.5, e.y)) * M.y * 255.0 + (M.y * -3.0 + (at.y - M.y * 0.25));
  vec2 d = vec2(top, bottom) / M.y - IN_TEXCOORD0.w;
  float crossBottom = EDGE(vec2(IN_TEXCOORD2.x, bottom + M.y)).y;
  vec2 area = orthogonalArea(vec2(crossTop, crossBottom), d);

  vec3 c = vec3(0.0, d.x * M.y, d.y * M.y) + uv.xyy;
  bool topNearer = abs(d.x) < abs(d.y);
  vec2 near = vec2(EDGE(c.xy + vec2(M.x, 0.0)).y, EDGE(c.xy - vec2(M.x * 2.0, 0.0)).y);
  vec2 first = clamp(1.25 - near, 0.0, 1.0) * area;
  vec2 kept = topNearer ? first : area;
  vec2 far = vec2(EDGE(c.xz + M).y, EDGE(M * vec2(-2.0, 1.0) + c.xz).y);
  vec2 second = kept * clamp(1.25 - far, 0.0, 1.0);
  return topNearer ? first : second;
}

void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 e = SAMPLE(Sampler_sPostInput0, uv).xy;
  vec4 weights = vec4(0.0);
  float top = e.x;
  if (e.y > 0.0) {
    vec2 d = diagonals(uv, e.x);
    if (d.x + d.y == 0.0) {
      weights.xy = horizontal(uv);
    } else {
      weights.xy = d;
      top = 0.0;
    }
  }
  if (top > 0.0) weights.zw = vertical(uv);
  OUT(o0, weights);
}
