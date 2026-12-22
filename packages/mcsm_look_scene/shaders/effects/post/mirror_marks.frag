#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The cells of the grid of a look's reflections with a surface that mirrors,
// which mesh/mesh_lit.frag marks in z of the glow target. The next frame's
// rays leave from those cells alone. A cell takes the marks around it too,
// so that a camera that moves meets them.
precision highp float;

uniform texture2D source;
uniform sampler s0;
#define source_S s0

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 mark;

void main() {
  // Four gathers around the cell, two pixels of the screen or a quarter of a
  // cell apart, whichever is more.
  vec2 pixel = 1.0 / vec2(textureSize(source, 0)), cell = max(abs(vec2(dFdx(uv.x), dFdy(uv.y))), 2.0 * pixel);
  float most = 0.0;
  for (int i = 0; i < 4; i++) {
    vec2 to = vec2(i & 1, i >> 1) * 2.0 - 1.0;
    vec4 z = textureGather(sampler2D(source, source_S), uv.xy + to * cell * 0.75, 2);
    most = max(most, max(max(z.x, z.y), max(z.z, z.w)));
  }
  mark = vec4(most > 0.0 ? 1.0 : 0.0, 0.0, 0.0, 0.0);
}
