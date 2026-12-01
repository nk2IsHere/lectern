#version 460 core
// One triangle over the whole target from gl_VertexIndex, no vertex buffer.
precision highp float;

void main() {
  vec2 p = vec2(float((gl_VertexIndex & 1) << 2),
                float((gl_VertexIndex & 2) << 1));
  gl_Position = vec4(p - 1.0, 0.0, 1.0);
}
