#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The haze of the distance. A thing far away takes the colour that the look's
// sky has behind it (bodies/look_sky.glsl). It is added to the scene, which the
// alpha scales. The meshes of the sky have drawn their colours already.
precision highp float;

uniform Sky {
  // xyz the view direction, w the camera's near plane
  vec4 forward;
  // xyz the right axis times the tangent of half the angle of view, w the far
  // plane
  vec4 right;
  // xyz the up axis times the tangent of half the angle of view, w the factor
  // of the camera's exposure
  vec4 up;
} cb0;
#include "Vibrant/bodies/look_sky.glsl"

uniform texture2D depth; // t0

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  float near = cb0.forward.w, far = cb0.right.w;
  float d = texelFetch(depth, ivec2(gl_FragCoord.xy), 0).r;
  // The depth is 1 at the near plane and 0 at the far one.
  float z = far * near / (d * (far - near) + near);
  vec2 at = uv.xy * vec2(2.0, -2.0) + vec2(-1.0, 1.0);
  vec3 ray = cb0.forward.xyz + at.x * cb0.right.xyz + at.y * cb0.up.xyz;
  float along = length(ray), away = z * along;
  vec3 view = ray / along;
  float haze = skyHaze(away);
  // The domes stand 280 to 1000 metres away. One that has the look's colours
  // already does not change with more of them, the others keep the shipped sky.
  haze *= mix(1.0, skyBlock.horizon.w, step(280.0, away)) * (1.0 - smoothstep(640.0, 740.0, away));
  // The clouds stand 300 to 700 metres away in a sky that does not end there,
  // thus they keep most of their own colour.
  haze *= 1.0 - 0.65 * smoothstep(200.0, 300.0, away) * smoothstep(0.05, 0.25, view.y);
  // The disc, whose square reaches 2.3 degrees from its middle, stays clear.
  if (skyBlock.disc.w > 0.0 && away > 100.0) {
    haze *= 1.0 - smoothstep(0.9988, 0.9992, dot(view, skyBlock.disc.xyz));
  }
  color = vec4(skyOf(view) * (haze * cb0.up.w), 1.0 - haze);
}
