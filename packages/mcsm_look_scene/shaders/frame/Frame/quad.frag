#version 460 core
// The screen quad's texel times its colour (quad.vert), premultiplied when
// the target takes it so.
precision highp float;

uniform FrameQuad {
  vec4 rect;
  vec4 uv;
  vec4 color;
  vec4 target;
}
cb0;

uniform texture2D image; // t0
uniform sampler s0;
#define image_S s0

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 color;

void main() {
  vec4 c = texture(sampler2D(image, image_S), uv) * cb0.color;
  if (cb0.target.z > 0.5) c.rgb *= c.a;
  color = c;
}
