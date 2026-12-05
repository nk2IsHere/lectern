#version 460 core
// The stencil copies' pixel stage: a depth target's stencil into a uint
// texture, which Direct3D reads through a stencil view that the engine
// cannot make. Each copy draw tests the stencil for one value and writes it
// where the stencil holds it, in .y as Direct3D's stencil view of D32S8 has
// it (the depth reduction reads the G-buffer's).
uniform StencilCopy {
  uvec4 data[1];
} cb0;
layout(location = 0) out uvec4 o0;
void main() { o0 = uvec4(0u, cb0.data[0].x, 0u, 0u); }
