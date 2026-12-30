#extension GL_EXT_samplerless_texture_functions : require
// The body of the programs of the haze and the air. HAZE gives a thing far away
// the colour that the look's sky has behind it (look_sky.glsl), whose own
// meshes have drawn that colour already. FOG then adds the light of the air in
// front of each pixel. LIGHT writes the scene of display values [source] with
// both in linear light. Without it they are added to the scene, which the
// alpha scales.
precision highp float;

#if FOG
#include "Vibrant/bodies/fog_block.glsl"
uniform texture3D integrated; // t0
uniform sampler s0;
#elif HAZE
uniform Sky {
  // xyz the view direction, w the camera's near plane
  vec4 forward;
  // xyz the right axis times the tangent of half the angle of view, w the far
  // plane
  vec4 right;
  // xyz the up axis times the tangent of half the angle of view, w the factor
  // of the camera's exposure
  vec4 up;
} cb0;
#endif
#if FOG || HAZE
uniform texture2D depth;
#endif
#if LIGHT
#include "Vibrant/bodies/display_values.glsl"
uniform texture2D source;
#endif
#if HAZE
#include "Vibrant/bodies/look_sky.glsl"

// The colour of the sky at the texture coordinates [at] with the share of it
// that a thing at the view depth [z] takes in w.
vec4 hazeAt(vec2 at, float z) {
  at = at * vec2(2.0, -2.0) + vec2(-1.0, 1.0);
  vec3 ray = cb0.forward.xyz + at.x * cb0.right.xyz + at.y * cb0.up.xyz;
  float along = length(ray), away = z * along;
  float haze = skyHaze(away);
  if (haze <= 0.0) return vec4(0.0);
  vec3 view = ray / along;
  // The domes stand 280 to 1000 metres away. One that has the look's colours
  // already does not change with more of them, the others keep the shipped sky.
  haze *= mix(1.0, skyBlock.horizon.w, step(280.0, away)) * (1.0 - smoothstep(640.0, 740.0, away));
  // The clouds stand 300 to 700 metres away in a sky that does not end there,
  // thus they keep most of their own colour.
  haze *= 1.0 - 0.65 * smoothstep(200.0, 300.0, away) * smoothstep(0.05, 0.25, view.y);
  // The disc, whose square reaches 2.3 degrees from its middle, stays clear. A
  // house or a hill before one that the dome draws keeps its haze.
  if (skyBlock.disc.w > 0.0 && away > (skyBlock.cloudShade.w > 0.0 ? 280.0 : 100.0)) {
    haze *= 1.0 - smoothstep(0.9988, 0.9992, dot(view, skyBlock.disc.xyz));
  }
  return vec4(skyOf(view), haze);
}
#endif

#if FOG
// The metres of air of the full density between the end of the grid and a thing
// at the view depth [z] in the direction [ray], which goes one metre deep. The
// air thins with the height, thus the horizon has the most of it.
float airBehind(vec3 ray, float z) {
  float d = cb0.depth.y, k = cb0.air.y;
  if (z <= d) return 0.0;
  float along = length(ray), up = k * ray.y;
  float from = cb0.camera.y - cb0.air.z + ray.y * d, to = from + ray.y * (z - d);
  // Below the height of the full density the air is even.
  float even = max(from, to) <= 0.0 ? z - d : min(from, to) < 0.0 ? min(from, to) / -abs(ray.y) : 0.0;
  float a = exp(-k * max(from, 0.0)), b = exp(-k * max(to, 0.0));
  float thin = abs(up) < 1e-5 ? (z - d - even) * a : abs(a - b) / abs(up);
  return along * (even + thin);
}

// The light of the air in front of a thing at the view depth [z] and in w the
// share of the thing that shows.
vec4 airAt(vec2 at, float z) {
  float n = cb0.grid.z;
  // The interleaved gradient noise of Jimenez hides the steps between
  // slices.
  float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
  float t = fogSlice(min(z, cb0.depth.y)) + (noise - 0.5) / n;
  vec4 fog = textureLod(sampler3D(integrated, s0), vec3(at, clamp(t - 0.5 / n, 0.5 / n, 1.0 - 0.5 / n)), 0.0);
  // The first slice starts at the camera. The fog keeps its value behind the
  // grid, where the scene's own fog goes on, and fades before the sky. Smoke
  // hides the sky as it hides a tree before it.
  float share = clamp(z / fogDepth(1.0 / n), 0.0, 1.0);
  float sky = mix(cb0.scatter.w, 1.0, cb0.beamDirection.w);
  share *= mix(1.0, sky, smoothstep(cb0.depth.y * 2.0, cb0.depth.y * 4.0, z));
  vec3 light = fog.rgb * share;
  float shows = mix(1.0, fog.a, share);
  if (cb0.distant.x > 0.0) {
    // What the grid holds stays before all things under the horizon and right
    // above it. The air behind it has the light from all sides alone.
    at = at * vec2(2.0, -2.0) + vec2(-1.0, 1.0);
    vec3 ray = cb0.forward.xyz + at.x * cb0.right.xyz + at.y * cb0.up.xyz;
    float level = exp(-6.0 * max(ray.y / length(ray), 0.0)) * min(cb0.distant.x, 1.0);
    light = mix(light, fog.rgb, level);
    shows = mix(shows, fog.a, level);
    float veil = 1.0 - exp(-cb0.air.x * cb0.distant.x * airBehind(ray, z));
    light += cb0.ambient.rgb * (veil * shows);
    shows *= 1.0 - veil;
  }
  light = mix(light, dot(light, vec3(0.3, 0.59, 0.11)) * cb0.tint.rgb, cb0.tint.w);
  return vec4(light, shows);
}
#endif

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  // The light that is added to the scene and the share of the scene that stays.
  vec4 air = vec4(0.0, 0.0, 0.0, 1.0);
#if FOG || HAZE
#if FOG
  float near = cb0.camera.w, far = cb0.right.w, exposed = cb0.bias.w;
#else
  float near = cb0.forward.w, far = cb0.right.w, exposed = cb0.up.w;
#endif
  float d = texelFetch(depth, ivec2(gl_FragCoord.xy), 0).r;
#if LIGHT
  // The depth of a scene of display values is 0 at the near plane.
  d = 1.0 - d;
#endif
  float z = far * near / (d * (far - near) + near);
#endif
#if HAZE
  vec4 haze = hazeAt(uv.xy, z);
  air = vec4(haze.rgb * (haze.w * exposed), 1.0 - haze.w);
#endif
#if FOG
  vec4 fog = airAt(uv.xy, z);
  air = vec4(fog.rgb * exposed + air.rgb * fog.w, air.w * fog.w);
#endif
#if LIGHT
  vec3 scene = toLinear(max(texelFetch(source, ivec2(gl_FragCoord.xy), 0).rgb, 0.0));
  color = vec4(air.rgb + scene * air.w, 1.0);
  // The branch never runs. It keeps the input in the stage's interface.
  if (gl_FragCoord.x < -1.0) color.r += uv.x;
#else
  color = air;
#endif
}
