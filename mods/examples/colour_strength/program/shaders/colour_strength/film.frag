#version 460 core
precision highp float;

uniform Film {
  // x the strength of the colours, y the exponent of the player's brightness,
  // z 1 where the frame holds display values and 0 where it holds linear light.
  vec4 film;
}
cb1;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0

layout(location = 0) out vec4 frag_color;

float encode(float x) {
  return x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1.0 / 2.4) - 0.055;
}

void main() {
  vec4 c = texelFetch(sampler2D(source, source_S), ivec2(gl_FragCoord.xy), 0);
  vec3 o = clamp(c.rgb, 0.0, 1.0);
  if (cb1.film.z < 0.5) o = vec3(encode(o.r), encode(o.g), encode(o.b));
  o = pow(o, vec3(cb1.film.y));
  float grey = dot(o, vec3(0.2126, 0.7152, 0.0722));
  frag_color = vec4(clamp(mix(vec3(grey), o, cb1.film.x), 0.0, 1.0), c.a);
}
