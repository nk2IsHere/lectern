#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// A particle in the air where nothing of the scene is before it. The colour is
// premultiplied.
precision highp float;
#include "Vibrant/bodies/weather_block.glsl"

uniform texture2D depth; // t0

layout(location = 0) flat in vec4 light;
layout(location = 1) in vec3 place;
layout(location = 0) out vec4 color;

void main() {
  float d = texelFetch(depth, ivec2(gl_FragCoord.xy * weather.target.y), 0).r;
  if (weather.forward.w > 0.5) d = 1.0 - d;
  float near = weather.camera.w, far = weather.right.w;
  if (far * near / (d * (far - near) + near) < place.z) discard;
  float part = 1.0;
  if (place.x >= 0.0) {
    // The texels of a streak have three opacities, as in the game's own rain.
    float n = fract(sin(floor(place.x) * 12.9898 + place.y * 78.233) * 43758.547);
    part = 0.4 + 0.3 * floor(n * 3.0);
  }
  color = light * part;
}
