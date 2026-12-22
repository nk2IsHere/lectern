#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The fog in front of each pixel, added to the scene, which the alpha
// scales. It takes the scene's depth after its last draw.
precision highp float;
#include "Vibrant/bodies/fog_block.glsl"

uniform texture3D integrated; // t0
uniform sampler s0;
uniform texture2D depth; // t1

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  float near = cb0.camera.w, far = cb0.right.w;
  float d = texelFetch(depth, ivec2(gl_FragCoord.xy), 0).r;
  // The depth is 1 at the near plane and 0 at the far one.
  float z = far * near / (d * (far - near) + near);
  float n = cb0.grid.z;
  // The interleaved gradient noise of Jimenez hides the steps between
  // slices.
  float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
  float t = fogSlice(min(z, cb0.depth.y)) + (noise - 0.5) / n;
  vec3 at = vec3(uv.xy, clamp(t - 0.5 / n, 0.5 / n, 1.0 - 0.5 / n));
  vec4 fog = textureLod(sampler3D(integrated, s0), at, 0.0);
  // The first slice starts at the camera. The fog keeps its value behind the
  // grid, where the scene's own fog goes on, and fades before the sky.
  float share = clamp(z / fogDepth(1.0 / n), 0.0, 1.0);
  share *= mix(1.0, cb0.scatter.w, smoothstep(cb0.depth.y * 2.0, cb0.depth.y * 4.0, z));
  vec3 light = fog.rgb * share;
  light = mix(light, dot(light, vec3(0.3, 0.59, 0.11)) * cb0.tint.rgb, cb0.tint.w);
  color = vec4(light * cb0.bias.w, mix(1.0, fog.a, share));
}
