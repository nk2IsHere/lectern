#version 460 core
// SMAA's colour edge detection in both seasons (each exe's
// FX_SMAA_EdgeDetect, the 2.7 form; formats/telltale/visual/post.md
// "Anti-aliasing"), of our own design over quad.vert's whole-target
// rectangle: an edge to the left and above where the colour's largest
// channel step reaches 0.1, kept where it is at least half the largest step
// around the pixel (one and two texels to each side, each against the
// centre: local contrast adaptation). A pixel with no edge is discarded,
// leaving the cleared target. The offsets, linear in the texture
// coordinate, are worked out here, not in the vertex stage.
precision highp float;

uniform FrameSmaa {
  // 1 / width, 1 / height, width, height.
  vec4 metrics;
  // x the reading of a picture of the extended range as the SDR picture's
  // 8-bit texels. 0 reads the texels as stored, 1 clamps
  // the display values and rounds them to 8 bits, 2 also encodes linear
  // light to sRGB first.
  vec4 mode;
}
cb1;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 frag_color;

vec3 read(vec2 at) {
  vec3 c = texture(sampler2D(source, source_S), at).rgb;
  if (cb1.mode.x < 0.5) return c;
  c = clamp(c, 0.0, 1.0);
  if (cb1.mode.x > 1.5) {
    c = mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055,
            vec3(greaterThan(c, vec3(0.0031308))));
  }
  return floor(c * 255.0 + 0.5) / 255.0;
}

float delta(vec3 c, vec2 at) {
  vec3 d = abs(c - read(at));
  return max(d.z, max(d.y, d.x));
}

void main() {
  vec2 px = cb1.metrics.xy;
  vec4 o1 = fma(px.xyxy, vec4(-1.0, 0.0, 0.0, -1.0), uv.xyxy);
  vec4 o2 = fma(px.xyxy, vec4(1.0, 0.0, 0.0, 1.0), uv.xyxy);
  vec4 o3 = fma(px.xyxy, vec4(-2.0, 0.0, 0.0, -2.0), uv.xyxy);
  vec3 c = read(uv);
  vec2 d = vec2(delta(c, o1.xy), delta(c, o1.zw));
  vec2 edges = vec2(greaterThanEqual(d, vec2(0.1)));
  if (edges.x + edges.y == 0.0) discard;
  float peak = max(max(delta(c, o2.xy), max(d.y, d.x)), 0.0);
  peak = max(delta(c, o2.zw), peak);
  peak = max(max(peak, delta(c, o3.xy)), delta(c, o3.zw));
  frag_color = vec4(vec2(greaterThanEqual(d, vec2(peak * 0.5))) * edges, 0.0,
                    0.0);
}
