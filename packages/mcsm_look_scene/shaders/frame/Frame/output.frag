#version 460 core
// The output pass of a display of a high dynamic range, drawn by the frame
// runner into the presentation copy in place of a copy of the back buffer.
// It applies the player's brightness to the display values, takes the
// picture to linear light, maps the range above paper white toward the
// display's peak and encodes the result to extended sRGB, where 1.0 is paper
// white. The curve h is the identity up to paper white. Above it the slope
// starts at 1 and the curve approaches the peak P.
precision highp float;

uniform FrameOutput {
  // x the brightness's exponent on display values. y 1 where the back buffer
  // holds display values, 0 where it holds linear light. z the peak P over
  // paper white. w 1 to leave out the curve.
  vec4 curve;
  // x the black level, from -1 to 1: the exponent of the encoded values
  // near black, 1 - x / 2 at black and near 1 from mid-grey up. 0 leaves
  // the values as they are.
  vec4 foot;
}
cb1;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 0) out vec4 frag_color;

// The sRGB curve, mirrored below 0 and continued above 1.
float encode(float x) {
  float a = abs(x);
  float e = a <= 0.0031308 ? a * 12.92 : 1.055 * pow(a, 1.0 / 2.4) - 0.055;
  return sign(x) * e;
}

float decode(float x) {
  float a = abs(x);
  float d = a <= 0.04045 ? a / 12.92 : pow((a + 0.055) / 1.055, 2.4);
  return sign(x) * d;
}

float highlight(float x, float peak) {
  if (x <= 1.0) return x;
  if (peak <= 1.0) return 1.0;
  float room = peak - 1.0;
  return 1.0 + room * (1.0 - exp(-(x - 1.0) / room));
}

void main() {
  vec4 c = texelFetch(sampler2D(source, source_S), ivec2(gl_FragCoord.xy), 0);
  bool display = cb1.curve.y > 0.5;
  vec3 o;
  for (int i = 0; i < 3; i++) {
    float v = max(c[i], 0.0);
    float d = display ? v : encode(v);
    if (cb1.curve.x != 1.0) d = pow(d, cb1.curve.x);
    float l = decode(d);
    if (cb1.curve.w < 0.5) l = highlight(l, cb1.curve.z);
    float e = encode(l);
    if (cb1.foot.x != 0.0 && e > 0.0) {
      float near = pow(1.0 - min(e, 1.0), 4.0);
      e = pow(e, 1.0 - 0.5 * cb1.foot.x * near);
    }
    o[i] = e;
  }
  frag_color = vec4(o, c.a);
}
