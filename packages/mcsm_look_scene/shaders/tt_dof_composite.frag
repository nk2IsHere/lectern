#version 460 core

// S1's DOF composite, the POST_NEW_DEPTH_OF_FIELD part of FX_PostColor
// (effect 22, ps 4593; post pass 0) ahead of its colour features:
//   x = clamp(2·r·(r ≥ 0 ? 1 : FarRadiusRescale), −1, 1), r = the full-size
//       prepared coc (the shader's dp2add doubles it);
//   x > 0.1: x = min(1.5x, 1);
//   far = mix(FarV1x, FarV2x, FarMax > 0.5 ? 2·(FarMax − 0.5) : 0);
//   c = mix(C, far, 2·min(FarMax, 0.5)·|x|);
//   α = sat(N.a·CoverageBoost), n = N.rgb·(N.a ≥ 0.001 ? 1/N.a : 1000)·α;
//   c = c·(1 − α) + n; c += (1 − NearMax)·α·(C − c).

precision highp float;

#include <tt_dof.glsl>

uniform sampler2D input_color;
uniform sampler2D dof_full;
uniform sampler2D near_v;
uniform sampler2D far_v1;
uniform sampler2D far_v2;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec4 src = texture(input_color, v_uv);
  // C unclamped: S1's PostColor reads the glow combine's RGBM colour (up
  // to 16) as C; the blurs come from the clamped RGBA8 prepare.
  vec3 col = max(src.rgb, vec3(0.0));
  float r = texture(dof_full, v_uv).a * 2.0 - 1.0;
  float x = clamp(2.0 * r * (r >= 0.0 ? 1.0 : dof.mixes.z), -1.0, 1.0);
  if (0.1 - x < 0.0) x = min(1.5 * x, 1.0);
  float farMax = dof.mixes.y;
  float t2 = (0.5 - farMax >= 0.0) ? 0.0 : 2.0 * (farMax - 0.5);
  vec3 f1 = texture(far_v1, v_uv).rgb;
  vec3 far = f1 + t2 * (texture(far_v2, v_uv).rgb - f1);
  vec3 c = col + (2.0 * min(farMax, 0.5) * abs(x)) * (far - col);
  vec4 n = texture(near_v, v_uv);
  float inv = (n.a - 0.001 >= 0.0) ? 1.0 / n.a : 1000.0;
  float alpha = clamp(n.a * dof.mixes.w, 0.0, 1.0);
  c = c * (1.0 - alpha) + n.rgb * inv * alpha;
  c += (1.0 - dof.mixes.x) * alpha * (col - c);
  frag_color = vec4(c, src.a);
}
