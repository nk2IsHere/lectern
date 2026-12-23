#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// The depth of the opaque scene in a target of its own, which the water and the
// glass over it read while they test against the depth itself.
precision highp float;

uniform texture2D source;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 depth;

void main() {
  depth = vec4(texelFetch(source, ivec2(gl_FragCoord.xy), 0).x);
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) depth.x += uv.x;
}
