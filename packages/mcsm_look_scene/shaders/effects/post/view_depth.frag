#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The distance along the view of the opaque scene, from its depth buffer. The
// draws of the depth write no colour, which lets a GPU put out several times as
// many hidden pixels.
precision highp float;

uniform texture2D depth;

uniform ViewDepth {
  // The device depth is x less y over the distance
  vec4 terms;
}
info;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  color = vec4(info.terms.y / (info.terms.x - texelFetch(depth, ivec2(gl_FragCoord.xy), 0).r));
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
}
