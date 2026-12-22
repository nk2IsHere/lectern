#version 460 core
// vertex post/screen.vert
// A copy of the scene's colour, which a look's water reads while it draws
// into the scene.
precision highp float;

uniform texture2D source;
uniform sampler s0;
#define source_S s0

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  color = textureLod(sampler2D(source, source_S), uv.xy, 0.0);
}
