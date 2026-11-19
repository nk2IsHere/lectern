#version 460 core

// The render scale's scaling pass for S1's frame: the 3D scenes' finished
// picture, worked out at a fraction of the view's size, scaled up before
// the UI scenes draw over it at the view's own pixels. A Catmull-Rom
// filter along one axis a pass (the rows, then the columns), its weights
// exact for each pixel's place, kept within the range of the two texels
// around the place so a hard edge gets no bright or dark rim; the texels
// are taken and written as stored (display-encoded). The same filter as
// the exe passes' frame scales with (mcsm_convert effects/post/upscale.frag).

precision highp float;

uniform sampler2D input_color;

uniform UpscaleInfo {
  vec4 axis;  // xy the pass's axis (1, 0 or 0, 1), z source texels a pixel along it
}
upscale;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  ivec2 axis = ivec2(upscale.axis.xy);
  ivec2 across = ivec2(gl_FragCoord.xy) * (ivec2(1) - axis);
  ivec2 size = textureSize(input_color, 0);
  int last = size.x * axis.x + size.y * axis.y - 1;
  float at = dot(gl_FragCoord.xy, upscale.axis.xy) * upscale.axis.z - 0.5;
  float base = floor(at);
  float t = at - base, t2 = t * t, t3 = t2 * t;
  int first = int(base) - 1;
  vec4 a = texelFetch(input_color, across + axis * clamp(first, 0, last), 0);
  vec4 b = texelFetch(input_color, across + axis * clamp(first + 1, 0, last), 0);
  vec4 c = texelFetch(input_color, across + axis * clamp(first + 2, 0, last), 0);
  vec4 d = texelFetch(input_color, across + axis * clamp(first + 3, 0, last), 0);
  vec4 sum = a * (-0.5 * t3 + t2 - 0.5 * t)
    + b * (1.5 * t3 - 2.5 * t2 + 1.0)
    + c * (-1.5 * t3 + 2.0 * t2 + 0.5 * t)
    + d * (0.5 * t3 - 0.5 * t2);
  frag_color = clamp(sum, min(b, c), max(b, c));
}
