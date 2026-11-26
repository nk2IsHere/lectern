// A render scale's scaling pass in both seasons (drawn over quad.vert's
// rectangle of the whole target): the 3D view's finished picture, worked
// out at a fraction of the view's size, scaled up before the UI draws over
// it at the view's own pixels. A Catmull-Rom filter along one axis a pass
// (upscale_rows.frag, then upscale_columns.frag: 8 texels a pixel where one
// pass reads 16), its weights exact for each pixel's place (no sampler),
// kept within the range of the two texels around the place so a hard edge
// gets no bright or dark rim. The texels are taken and written as stored
// (display encoded): filtered as the eye sees them. The arithmetic is S2's
// earlier form of the pass in its order, so its frames keep their bits.
precision highp float;
precision highp int;

uniform FrameUpscale {
  // The target's width and height in pixels.
  vec4 target;
}
cb1;

uniform texture2D source;

layout(location = 0) out vec4 frag_color;

#ifdef UPSCALE_COLUMNS
#define AXIS y
#define TEXEL(i) texelFetch(source, ivec2(pixel.x, clamp(first + i, 0, last)), 0)
#else
#define AXIS x
#define TEXEL(i) texelFetch(source, ivec2(clamp(first + i, 0, last), pixel.y), 0)
#endif

void main() {
  ivec2 pixel = ivec2(gl_FragCoord.xy);
  int size = textureSize(source, 0).AXIS;
  int last = size - 1;
  float at = gl_FragCoord.AXIS * float(size) / cb1.target.AXIS - 0.5;
  float base = floor(at);
  float t = at - base, t2 = t * t, t3 = t2 * t;
  int first = int(base) - 1;
  vec4 a = TEXEL(0), b = TEXEL(1), c = TEXEL(2), d = TEXEL(3);
  vec4 sum = a * (-0.5 * t3 + t2 - 0.5 * t)
    + b * (1.5 * t3 - 2.5 * t2 + 1.0)
    + c * (-1.5 * t3 + 2.0 * t2 + 0.5 * t)
    + d * (0.5 * t3 - 0.5 * t2);
  frag_color = clamp(sum, min(b, c), max(b, c));
}
