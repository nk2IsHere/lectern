#version 460 core
// The scene with the look, before the scene's own grading. It adds the bloom
// and applies the exposure in linear light.
precision highp float;
#include "Vibrant/bodies/display_values.glsl"

uniform Compose {
  // x the correction in stops, y the share of the adaptation, z and w its
  // lowest and highest result in stops
  vec4 exposure;
  // x the log2 luminance that needs no adaptation, y the strength of the
  // bloom, z 1 for a scene of display values, w 1 to write such values
  vec4 scene;
} cb0;

uniform texture2D scene; // t0
uniform sampler s0;
#define scene_S s0
uniform texture2D bloom; // t1
uniform sampler s1;
#define bloom_S s1
uniform texture2D exposure; // t2
uniform sampler s2;
#define exposure_S s2

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  vec3 c = max(texelFetch(sampler2D(scene, s0), ivec2(gl_FragCoord.xy), 0).rgb, 0.0);
  if (cb0.scene.z > 0.5) c = toLinear(c);
  c += texture(sampler2D(bloom, s1), uv.xy).rgb * cb0.scene.y;
  float adapted = texelFetch(sampler2D(exposure, s2), ivec2(0), 0).r;
  float stops = clamp((cb0.scene.x - adapted) * cb0.exposure.y,
                      cb0.exposure.z, cb0.exposure.w);
  c *= exp2(cb0.exposure.x + stops);
  color = vec4(cb0.scene.w > 0.5 ? toDisplay(c) : c, 1.0);
}
