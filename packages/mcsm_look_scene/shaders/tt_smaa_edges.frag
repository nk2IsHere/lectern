#version 460 core

// S1 FX_SMAA_EdgeDetect (effect 26, vs 5543 / ps 5544; post entry 15, the
// frame's colour → RT38 SMAA_Edges, cleared): SMAA 1x colour edge detection
// as the shipped SMAA 2.7 HLSL_3 build compiles it (threshold 0.1, local
// contrast adaptation 2, no predication). Transcribed from the shader pack's
// bytecode (formats/telltale/visual/post.md "Anti-aliasing"). The vertex stage's
// offsets are linear in the texture coordinate, so they are computed here.

precision highp float;

uniform SmaaInfo {
  // (1/width, 1/height, width, height): the exe's c8 is (1/w, 1/h).
  vec4 metrics;
}
smaa_info;

uniform sampler2D input_color;

in vec2 v_uv;
out vec4 frag_color;

float maxDelta(vec3 c, vec2 at) {
  vec3 t = abs(c - texture(input_color, at).rgb);
  return max(max(t.r, t.g), t.b);
}

void main() {
  vec2 px = smaa_info.metrics.xy;
  vec4 o1 = px.xyxy * vec4(-1.0, 0.0, 0.0, -1.0) + v_uv.xyxy;
  vec4 o2 = px.xyxy * vec4(1.0, 0.0, 0.0, 1.0) + v_uv.xyxy;
  vec4 o3 = px.xyxy * vec4(-2.0, 0.0, 0.0, -2.0) + v_uv.xyxy;
  vec3 c = texture(input_color, v_uv).rgb;
  // Left and top.
  vec2 delta = vec2(maxDelta(c, o1.xy), maxDelta(c, o1.zw));
  vec2 edges = vec2(delta.x - 0.1 >= 0.0 ? 1.0 : 0.0,
                    delta.y - 0.1 >= 0.0 ? 1.0 : 0.0);
  if (edges.x + edges.y <= 0.0) discard;
  // Right and bottom, then two to the left and two up, each against the
  // centre (2.7 compares C − Cleftleft, not Cleft − Cleftleft).
  float m = max(max(max(delta.x, delta.y), maxDelta(c, o2.xy)),
                maxDelta(c, o2.zw));
  float m2 = max(max(m, maxDelta(c, o3.xy)), maxDelta(c, o3.zw));
  vec2 keep = delta - 0.5 * m2;
  frag_color = vec4(keep.x >= 0.0 ? edges.x : 0.0,
                    keep.y >= 0.0 ? edges.y : 0.0, 0.0, 0.0);
}
