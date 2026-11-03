#version 460
// A full-target triangle pair for readback_words.frag.
in vec2 position;

void main() {
  gl_Position = vec4(position, 0.0, 1.0);
}
