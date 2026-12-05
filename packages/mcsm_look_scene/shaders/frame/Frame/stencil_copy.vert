#version 460 core
// The stencil copies' vertex stage: a triangle over the whole target, its
// clip-space corners given as positions. A vertex stage of a shader bundle
// needs an input.
layout(location = 0) in vec2 vsi0_POSITION0;
void main() { gl_Position = vec4(vsi0_POSITION0, 0.0, 1.0); }
