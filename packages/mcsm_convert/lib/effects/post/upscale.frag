#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// Our own passes for a render scale under 100 %: the 3D view's anti-aliased
// picture, worked out at a fraction of the view's size, scaled up to the
// view before the UI scenes draw over it at the view's own pixels. A
// Catmull-Rom filter along one axis a pass (along the rows first, then,
// with UPSCALE_COLUMNS, along the columns: 8 texels a pixel where the
// filter in one pass read 16 and cost 1.2 ms of a 3600 x 2025 view), its
// weights exact for each pixel's place (no sampler), kept within the range
// of the two texels around the place so a hard edge gets no bright or dark
// rim. The texels are taken and written as stored (sRGB-encoded): filtered
// as the eye sees them.
precision highp float;
precision highp int;
// BufferCamera
uniform texture2D Mcsm_UpscaleSource; // t0
layout(location = 0) out vec4 pso0;

#ifdef UPSCALE_COLUMNS
#define AXIS y
#define TEXEL(i) texelFetch(Mcsm_UpscaleSource, ivec2(pixel.x, clamp(first + i, 0, last)), 0)
#else
#define AXIS x
#define TEXEL(i) texelFetch(Mcsm_UpscaleSource, ivec2(clamp(first + i, 0, last), pixel.y), 0)
#endif

void main() {
  ivec2 pixel = ivec2(gl_FragCoord.xy);
  int size = textureSize(Mcsm_UpscaleSource, 0).AXIS;
  int last = size - 1;
  // The camera block is filled for the pass's target, the view's size
  // along the axis.
  float at = gl_FragCoord.AXIS * float(size) / float(Camera.sViewportInt.AXIS) - 0.5;
  float base = floor(at);
  float t = at - base, t2 = t * t, t3 = t2 * t;
  int first = int(base) - 1;
  vec4 a = TEXEL(0), b = TEXEL(1), c = TEXEL(2), d = TEXEL(3);
  vec4 sum = a * (-0.5 * t3 + t2 - 0.5 * t)
    + b * (1.5 * t3 - 2.5 * t2 + 1.0)
    + c * (-1.5 * t3 + 2.0 * t2 + 0.5 * t)
    + d * (0.5 * t3 - 0.5 * t2);
  pso0 = clamp(sum, min(b, c), max(b, c));
}
