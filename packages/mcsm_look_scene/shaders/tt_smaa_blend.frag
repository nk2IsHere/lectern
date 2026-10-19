#version 460 core

// S1 FX_SMAA_Final (effect 28, vs 5547 / ps 5548; post entry 17, the
// frame's colour + RT39 SMAA_Blend → the back buffer): SMAA 2.7's
// neighbourhood blending, one bilinear fetch toward the heaviest of the
// four crossing lines. Transcribed from the shader pack's bytecode.

precision highp float;

uniform SmaaInfo {
  vec4 metrics;
}
smaa_info;

uniform sampler2D input_color;
uniform sampler2D blend_weights;

in vec2 v_uv;
out vec4 frag_color;

void main() {
  vec2 px = smaa_info.metrics.xy;
  vec4 o = px.xyxy * vec4(1.0, 0.0, 0.0, 1.0) + v_uv.xyxy;
  vec4 centre = textureLod(blend_weights, v_uv, 0.0);
  // a = (right line from this pixel, bottom neighbour's g, left, right
  // neighbour's a).
  vec4 a = vec4(centre.x, textureLod(blend_weights, o.zw, 0.0).y, centre.z,
                textureLod(blend_weights, o.xy, 0.0).w);
  if (dot(a, vec4(1.0)) < 9.999999747378752e-06) {
    frag_color = textureLod(input_color, v_uv, 0.0);
    return;
  }
  float ox = a.z - a.w >= 0.0 ? -a.z : a.w;
  float oy = a.x - a.y >= 0.0 ? -a.x : a.y;
  vec2 off = abs(oy) - abs(ox) >= 0.0 ? vec2(0.0, oy) : vec2(ox, 0.0);
  frag_color = textureLod(input_color, off * px + v_uv, 0.0);
}
