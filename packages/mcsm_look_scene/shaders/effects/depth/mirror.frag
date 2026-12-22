#version 460 core
// vertex depth/mirror.vert
// The side of the nearest water or pane towards the camera and its depth
// along the view.
precision highp float;

#include "bodies/buffer_camera.glsl"

layout(location = 0) in vec4 place;
layout(location = 0) out vec4 pane;

void main() {
  vec3 side = normalize(cross(dFdx(place.xyz), dFdy(place.xyz)));
  if (dot(side, Camera.sCameraPosition - place.xyz) < 0.0) side = -side;
  pane = vec4(side, place.w);
}
