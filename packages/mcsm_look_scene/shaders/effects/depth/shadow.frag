#version 460 core
// vertex depth/shadow.vert
// The pixel stage of a cascade's draw: Direct3D's depth clamp per pixel, the
// depth that the vertex stage gives clamped to [0, 1]. A local light's map
// draws without a pixel stage. The shipped pixel stages of the drawn keys
// discard nothing and the maps hold depth only.
precision highp float;

layout(location = 15) noperspective in float depth;

void main() {
  gl_FragDepth = clamp(depth, 0.0, 1.0);
}
