#version 460 core
// A rectangle of the target in pixels with its texture's rectangle: the
// screen quads both exes draw over their frames (the screen overlays, the
// cursor). Four strip vertices from gl_VertexIndex, no vertex buffer.
precision highp float;

uniform FrameQuad {
  // x, y, width and height in the target's pixels, y down.
  vec4 rect;
  // u0, v0, u1, v1: the texture's rectangle.
  vec4 uv;
  // The colour the texture is multiplied by.
  vec4 color;
  // The target's width and height in pixels; z 1 writes premultiplied
  // alpha (GameApp.exe's layers), 0 straight alpha (Minecraft2.exe's).
  vec4 target;
}
cb0;

layout(location = 0) out vec2 uv;

void main() {
  vec2 c = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1));
  vec2 p = cb0.rect.xy + c * cb0.rect.zw;
  gl_Position = vec4(p.x / cb0.target.x * 2.0 - 1.0,
                     1.0 - p.y / cb0.target.y * 2.0, 0.0, 1.0);
  uv = mix(cb0.uv.xy, cb0.uv.zw, c);
}
