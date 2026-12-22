// The sRGB curve between display values and linear light, continued above 1.
vec3 toLinear(vec3 c) {
  return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)),
             vec3(greaterThan(c, vec3(0.04045))));
}

vec3 toDisplay(vec3 c) {
  return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055,
             vec3(greaterThan(c, vec3(0.0031308))));
}
