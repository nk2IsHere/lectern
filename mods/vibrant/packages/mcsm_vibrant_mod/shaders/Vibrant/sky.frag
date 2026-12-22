#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The mood's sky over the painted one, the glow around the disc of the sun or
// the moon and the colour of the horizon over far things, added to the scene,
// which the alpha scales.
precision highp float;

uniform Sky {
  // xyz the view direction, w the camera's near plane
  vec4 forward;
  // xyz the right axis times the tangent of half the angle of view, w the far
  // plane
  vec4 right;
  // xyz the up axis times the tangent of half the angle of view, w the size
  // of the glow
  vec4 up;
  // xyz the direction to the disc, w the strength of its glow
  vec4 disc;
  // rgb the glow's colour, w the share of the painted sky that is replaced
  vec4 halo;
  // rgb the colour above, w the height over the horizon in which the colours
  // blend
  vec4 zenith;
  // rgb the colour at the horizon, w the haze per metre
  vec4 horizon;
  // x the distance from which things take the haze
  vec4 haze;
} cb0;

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
  float along = length(ray);
  vec3 view = ray / along;
  // The sky's meshes stand 300 metres away and farther.
  float sky = smoothstep(300.0, 500.0, z * along);

  // Three lobes, a bright one at the edge of the disc and two wide ones.
  float off = (1.0 - dot(view, cb0.disc.xyz)) / (cb0.up.w * cb0.up.w);
  float wide = 0.22 * exp(-28.0 * off) + 0.08 * exp(-5.0 * off);
  float glow = cb0.disc.w * (exp(-260.0 * off) + wide);
  // Below the horizon the ground is in front of the glow.
  glow *= smoothstep(-0.15, 0.02, view.y);

  vec3 horizon = cb0.horizon.rgb;
  float up = exp(-max(view.y, 0.0) / cb0.zenith.w);
  vec3 paint = mix(cb0.zenith.rgb, horizon, up);
  float share = cb0.halo.w;
  float haze = 1.0 - exp(-max(z * along - cb0.haze.x, 0.0) * cb0.horizon.w);

  vec3 above = paint * share + cb0.halo.rgb * glow;
  vec3 before = (horizon + cb0.halo.rgb * (cb0.disc.w * wide)) * haze;
  color = vec4(mix(before, above, sky), mix(1.0 - haze, 1.0 - share, sky));
}
