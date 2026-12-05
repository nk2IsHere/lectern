#version 460 core
// vertex post/screen_ndc.vert

// S1's DOF blurs (ps for effects 58–63; post passes 42–47), one output per
// draw (the exe writes near and far as two render targets of one pass):
// mode 0 near H (effect 58 oC0), 1 far (58/59 oC1, 62/63 oC0), 2 near V
// (59 oC0). Taps at i·step for i in [−r, r], weights w[|i|].
//   near H: Σ w·(A.rgb·α, α)/Σw, α = sat(4·a·MaxCoc·InvNearRadius)
//   near V: Σ w·N/Σw
//   far: c = (0.25 − a·MaxCoc ≥ 0) ? w : 0, s = sat(4·b·MaxCoc) of the
//        centre, k = s + (1 − s)·c; (Σ k·A.rgb/Σ k, centre alpha)
// where a = A.a·2 − 1 is a tap's signed coc and b the centre's.

precision highp float;

#include "bodies/dof_info.glsl"

uniform texture2D source_image;
uniform sampler s0;
#define source_image_S s0

uniform DofBlurInfo {
  vec4 step;     // xy: one tap in uv
  vec4 mode;     // x: mode, y: radius r
  vec4 w0;       // w[0..3]
  vec4 w1;       // w[4..5]
}
blur;

in vec2 v_uv;
out vec4 frag_color;

float W(int i) {
  int k = abs(i);
  return k < 4 ? blur.w0[k] : blur.w1[k - 4];
}

void main() {
  int mode = int(blur.mode.x + 0.5);
  int r = int(blur.mode.y + 0.5);
  float maxCoc = dof.scales.z;
  if (mode == 1) {
    vec4 centre = texture(sampler2D(source_image, source_image_S), v_uv);
    float s = clamp((centre.a * 2.0 - 1.0) * maxCoc * 4.0, 0.0, 1.0);
    vec3 sum = vec3(0.0);
    float ks = 0.0;
    for (int i = -5; i <= 5; i++) {
      if (i < -r || i > r) continue;
      vec4 a = texture(sampler2D(source_image, source_image_S), v_uv + float(i) * blur.step.xy);
      float c = (0.25 - (a.a * 2.0 - 1.0) * maxCoc >= 0.0) ? W(i) : 0.0;
      float k = s + (1.0 - s) * c;
      sum += a.rgb * k;
      ks += k;
    }
    frag_color = vec4(sum / ks, centre.a);
    return;
  }
  vec4 sum = vec4(0.0);
  float ws = 0.0;
  for (int i = -5; i <= 5; i++) {
    if (i < -r || i > r) continue;
    vec4 a = texture(sampler2D(source_image, source_image_S), v_uv + float(i) * blur.step.xy);
    float w = W(i);
    if (mode == 0) {
      float alpha = clamp((a.a * 2.0 - 1.0) * maxCoc * dof.scales.w * 4.0, 0.0, 1.0);
      a = vec4(a.rgb * alpha, alpha);
    }
    sum += a * w;
    ws += w;
  }
  frag_color = sum / ws;
}
