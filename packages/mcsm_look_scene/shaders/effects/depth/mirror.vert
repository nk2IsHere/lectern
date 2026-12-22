#version 460 core
// The vertex stage of the water and the panes of a build-time mod's look in
// the map from which their reflections leave (post/mirror_trace.frag).
precision highp float;
precision highp int;

#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_object.glsl"
#include "bodies/buffer_instance.glsl"

layout(location = 0) in vec4 vsi0_POSITION0;

layout(location = 0) out vec4 place;

void main() {
  vec4 p = vsi0_POSITION0;
  vec4 at = vec4(p.xyz * Instance.sMeshPositionScale + p.w * Instance.sMeshPositionWScale + Instance.sMeshPositionOffset, 1.0);
  place = vec4(dot(at, Object.sWorldMatrix[0]), dot(at, Object.sWorldMatrix[1]), dot(at, Object.sWorldMatrix[2]), 1.0);
  gl_Position = Camera.sViewProjectionMatrix * place;
  place.w = gl_Position.w;
}
