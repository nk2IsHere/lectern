// The player's brightness over the 3D picture: a gamma curve on the
// picture's display values, out = in ^ uExponent, with its alpha kept.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uExponent;
uniform sampler2D uPicture;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 c = texture(uPicture, uv);
  vec3 rgb = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
  fragColor = vec4(pow(rgb, vec3(uExponent)) * c.a, c.a);
}
