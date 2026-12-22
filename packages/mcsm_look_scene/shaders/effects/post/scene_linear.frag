#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// A scene of display values in linear light, for the sky and the air of a
// look, and its depth from 1 at the near plane to 0 at the far one.
precision highp float;

uniform texture2D source;
uniform texture2D depth;

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 reversed;

void main() {
  ivec2 at = ivec2(gl_FragCoord.xy);
  vec4 c = texelFetch(source, at, 0);
  vec3 display = max(c.rgb, 0.0);
  color = vec4(mix(display / 12.92, pow((display + 0.055) / 1.055, vec3(2.4)), vec3(greaterThan(display, vec3(0.04045)))), c.a);
  reversed = vec4(1.0 - texelFetch(depth, at, 0).r);
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
}
