#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The linear depth of every second pixel in both directions, from which
// post/view_occlusion.frag takes its lines through the view. They reach over a
// large part of the view. Their texels lie four times as close together in the
// memory here, which halves the time of that pass. The levels after the first
// one are made from the one before.
precision highp float;

uniform texture2D depth;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  color = vec4(texelFetch(depth, min(ivec2(gl_FragCoord.xy) * 2, textureSize(depth, 0) - 1), 0).r);
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
}
