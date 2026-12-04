#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// Our own pass before the depth of field's blurs, the reach map: per tile
// of 16 x 16 texels, whether a near pixel lies within the near blur's
// radius of any of its texels along the row (.r, which the horizontal blur
// asks) and within it both ways (.g, the vertical blur's: the near field
// the horizontal blur wrote, a radius up or down). A blur's tap reads the
// two texels around it, so a tap inside the radius reads no texel beyond
// the radius rounded up; one texel more is allowed for.
precision highp float;
precision highp int;

#include "bodies/buffer_post.glsl"

uniform texture2D Mcsm_DofNear;
layout(location = 0) out vec4 o0;
void main() {
  ivec2 last = textureSize(Mcsm_DofNear, 0) - 1;
  ivec2 tile = ivec2(gl_FragCoord.xy);
  int reach = (16 + int(ceil(Post.sDofNearBlurRadiusPixels))) / 16;
  float row = 0.0, box = 0.0;
  for (int y = -reach; y <= reach; y++) {
    for (int x = -reach; x <= reach; x++) {
      float near = texelFetch(Mcsm_DofNear, clamp(tile + ivec2(x, y), ivec2(0), last), 0).r;
      box = max(box, near);
      if (y == 0) row = max(row, near);
    }
  }
  o0 = vec4(row, box, 0.0, 0.0);
}
