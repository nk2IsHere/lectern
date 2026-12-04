#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// Our own passes before the depth of field's blurs: whether any texel of a
// block is a near pixel (a circle of confusion above zero, stored above
// 0.5), which alone add to the near field. Two steps of 4 x 4, the blurs'
// input into quarter-size blocks and those into tiles of 16 x 16 texels
// (OF_NEAR): one step of 16 x 16 put all its work on a target of
// a few GPU tiles and took 0.7 ms.
precision highp float;
precision highp int;

// static OF_NEAR
uniform texture2D Mcsm_DofSource;
#if OF_NEAR
#define NEAR(at) texelFetch(Mcsm_DofSource, at, 0).r
#else
#define NEAR(at) (texelFetch(Mcsm_DofSource, at, 0).w > 0.5 ? 1.0 : 0.0)
#endif
layout(location = 0) out vec4 o0;
void main() {
  ivec2 last = textureSize(Mcsm_DofSource, 0) - 1;
  ivec2 base = ivec2(gl_FragCoord.xy) * 4;
  float near = 0.0;
  for (int y = 0; y < 4; y++) {
    for (int x = 0; x < 4; x++) {
      near = max(near, NEAR(min(base + ivec2(x, y), last)));
    }
  }
  o0 = vec4(near, 0.0, 0.0, 0.0);
}
