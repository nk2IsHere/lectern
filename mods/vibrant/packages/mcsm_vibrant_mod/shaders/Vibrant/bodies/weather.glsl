#extension GL_EXT_samplerless_texture_functions : require
// The body of weather.vert and weather_fog.vert. An instance is a particle of
// embers, dust or rain. Its place follows from its number and the time alone.
// The particles fill the world with boxes that are all alike. The draw has the
// ones of a box before the camera. FOG gives a particle the air of the look
// before it.
precision highp float;
precision highp int;
#include "Vibrant/bodies/weather_block.glsl"
#include "Vibrant/bodies/display_values.glsl"
#if FOG
#include "Vibrant/bodies/fog_block.glsl"
uniform texture3D integrated; // t0
uniform sampler s0;
#endif

// The light with the alpha that has scaled it
layout(location = 0) flat out vec4 light;
// x the place along a streak in texels, negative for a square, y a number of
// the particle from 0 to 1, z the view depth
layout(location = 1) out vec3 place;

const int EMBERS = 0, DUST = 1, RAIN = 2;
const float STREAK = 0.03125, TEXEL = 0.0625;

// Three numbers from 0 to 1 of the particle [i], after the pcg3d of Jarzynski
// and Olano.
vec3 numbers(int i, int kind, int of) {
  uvec3 v = uvec3(uint(i), uint(kind), uint(of)) * 1664525u + 1013904223u;
  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;
  v ^= v >> 16u;
  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;
  return vec3(v >> 8u) / 16777216.0;
}

// A wave that ends where it begins as the time starts again, thus with a whole
// count of [turns] in the 64 seconds.
float wave(float turns, float start) {
  return sin(6.2831853 * fract(turns * weather.sides.w / 64.0 + start));
}

// The brightness of an ember, which lights up, flickers and goes out. Few of
// them reach the top of the box, whose height goes from 0 to 1.
float emberLight(vec3 a, vec3 c, float height) {
  float life = fract(a.y + weather.sides.w * (7.0 + floor(c.x * 6.0)) / 64.0);
  float lit = smoothstep(0.0, 0.08, life) * (1.0 - smoothstep(0.5, 1.0, life));
  lit *= 1.0 - smoothstep(0.45, 0.95, height + 0.3 * (c.y - 0.5));
  lit *= 0.75 + 0.17 * wave(90.0 + floor(c.z * 60.0), c.x) + 0.08 * wave(260.0 + floor(c.y * 90.0), c.z);
  // Whole steps, as a texel has one colour
  return floor(lit * 5.0 + 0.5) / 5.0;
}

#if FOG
// [c] of the opacity [alpha] behind the air of the look, as airAt of air.glsl
// has it.
vec3 behindAir(vec3 c, float alpha, vec2 at, float z) {
  float n = cb0.grid.z;
  float t = fogSlice(min(z, cb0.depth.y)) - 0.5 / n;
  vec4 air = textureLod(sampler3D(integrated, s0), vec3(at, clamp(t, 0.5 / n, 1.0 - 0.5 / n)), 0.0);
  vec3 before = mix(air.rgb, dot(air.rgb, vec3(0.3, 0.59, 0.11)) * cb0.tint.rgb, cb0.tint.w);
  return c * air.a + before * (alpha * weather.fogRange.z);
}
#endif

void main() {
  int i = gl_InstanceIndex, kind = EMBERS;
  if (i >= int(weather.drift[EMBERS].w)) {
    i -= int(weather.drift[EMBERS].w);
    kind = DUST;
    if (i >= int(weather.drift[DUST].w)) {
      i -= int(weather.drift[DUST].w);
      kind = RAIN;
    }
  }
  light = vec4(0.0);
  place = vec3(-1.0, 0.0, 0.0);
  gl_Position = vec4(2.0, 2.0, 0.0, 1.0);

  vec3 a = numbers(i, kind, 0), b = numbers(i, kind, 1), c = numbers(i, kind, 2);
  float side = weather.sides[kind];
  // An eighth is the finest step of the pace with which the way can start again
  // after 8 boxes.
  float pace = (6.0 + floor(b.x * 5.0)) / 8.0;
  vec3 ahead = weather.forward.xyz * (0.4 * side);
  vec3 inBox = fract(a + weather.drift[kind].xyz * pace - (weather.camera.xyz + ahead) / side);
  vec3 fromMiddle = (inBox - 0.5) * side;
  vec3 at = ahead + fromMiddle;
  if (kind != RAIN) {
    float wide = kind == EMBERS ? 0.35 : 0.2;
    at += wide * vec3(wave(8.0 + floor(b.y * 14.0), a.x), wave(6.0 + floor(b.z * 12.0), a.y),
                      wave(9.0 + floor(c.z * 12.0), a.z));
  }
  float z = dot(at, weather.forward.xyz);
  if (z < 0.5) return;

  // The box ends without an edge. Near the camera the particles get fewer, and
  // none is closer than 1.5 metres.
  float share = 1.0 - smoothstep(0.8, 1.0, length(fromMiddle) / (0.5 * side));
  float size = kind == RAIN ? STREAK : weather.colour[kind].w * (0.5 + 0.5 * floor(b.z * 3.0));
  float closest = 1.5 + 5.0 * b.y * b.y + (kind == RAIN ? 0.5 * weather.fall.w : size);
  share *= smoothstep(closest, closest + 1.0, length(at));
  vec3 lit = weather.colour[kind].rgb * weather.target.z;
  if (kind == EMBERS) {
    float glow = emberLight(a, c, inBox.y);
    lit *= glow;
    share *= step(0.1, glow);
  } else if (kind == DUST) {
    lit *= 0.5 + 0.5 * floor(c.x * 3.0);
  } else {
    share *= 0.5;
  }

  // A thing smaller than a pixel would flicker. It is as wide as one and shows
  // less.
  float wide = max(size, weather.target.x * z);
  share *= kind == RAIN ? size / wide : size * size / (wide * wide);
  if (share < 0.004) return;

  vec2 corner = vec2(float(gl_VertexIndex & 1), float(gl_VertexIndex >> 1)) - 0.5;
  vec3 p = at;
  if (kind == RAIN) {
    vec3 across = cross(weather.fall.xyz, at);
    p += across * (corner.x * wide / max(length(across), 1e-4)) + weather.fall.xyz * (corner.y * weather.fall.w);
    place.x = (corner.y + 0.5) * weather.fall.w / TEXEL;
  } else {
    p += (corner.x * normalize(weather.right.xyz) + corner.y * normalize(weather.up.xyz)) * wide;
  }
  place.yz = vec2(c.x, dot(p, weather.forward.xyz));
  gl_Position = vec4(dot(p, weather.right.xyz), dot(p, weather.up.xyz), 0.5 * place.z, place.z);

  float own = 1.0 - exp2(-weather.fog.w * max(length(at) - weather.fogRange.x, 0.0));
  lit = mix(lit, weather.fog.rgb * weather.fogRange.z, min(own, weather.fogRange.y));
  lit *= share;
#if FOG
  vec2 seen = vec2(dot(at, weather.right.xyz), dot(at, weather.up.xyz)) / z;
  lit = behindAir(lit, share, seen * vec2(0.5, -0.5) + 0.5, z);
#endif
  lit *= weather.up.w;
  if (weather.target.w > 0.5) lit = toDisplay(lit / share) * share;
  light = vec4(lit, share);
}
