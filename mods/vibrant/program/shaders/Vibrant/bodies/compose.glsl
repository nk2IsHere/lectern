// The body of compose.frag and compose_glow.frag. GLOWING brightens the
// surfaces that glow, as the glow of the original game lies on them too.
precision highp float;
#include "Vibrant/bodies/display_values.glsl"

uniform Compose {
  // x the correction in stops, y the share of the adaptation, z and w its
  // lowest and highest result in stops
  vec4 exposure;
  // x the log2 luminance that needs no adaptation, y the strength of the
  // bloom, z 1 for a scene of display values, w 1 to write such values
  vec4 scene;
  // x the pixels to a side of the bloom's square cells, 0 for a smooth bloom
  vec4 cells;
#if GLOWING
  // x how much brighter a glowing surface gets, y the light at which that
  // ends and z how much more a block that glows itself gets, w the share of
  // the light over that end which turns it white
  vec4 glow;
#endif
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

#if GLOWING
uniform texture2D glow; // t3
uniform sampler s3;
#define glow_S s3
uniform texture2D glowOver; // t4
uniform sampler s4;
#define glowOver_S s4
#endif

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 color;

void main() {
  vec3 c = max(texelFetch(sampler2D(scene, s0), ivec2(gl_FragCoord.xy), 0).rgb, 0.0);
  if (cb0.scene.z > 0.5) c = toLinear(c);
#if GLOWING
  // Not beyond the white of the screen, where lava and windows would lose
  // their colour. In the extended range a block that glows itself goes on, but
  // no beam of light on a wall. The dark texels of a glowing block get less of
  // it, as the swirls of a portal would end as bright as what is between them.
  // A beam, which is over other things, brightens the darkest wall behind it.
  float most = max(c.r, max(c.g, c.b));
  float own = texture(sampler2D(glow, s3), uv.xy).x * smoothstep(0.02, 0.5, most);
  float glows = max(own, texture(sampler2D(glowOver, s4), uv.xy).x);
  float brightest = mix(1.1, cb0.glow.y, clamp(own, 0.0, 1.0));
  float more = (1.0 + cb0.glow.x * glows) * (1.0 + cb0.glow.z * own), end = max(brightest / max(most, 1e-4), 1.0);
  // The original game ends each colour on its own, thus a strong glow is white
  // with a coloured edge.
  vec3 white = min(c * more, vec3(max(brightest, most)));
  c = mix(c * min(more, end), white, cb0.glow.w);
#endif
  vec3 around = cb0.cells.x > 0.0 ? texelFetch(sampler2D(bloom, s1), ivec2(gl_FragCoord.xy / cb0.cells.x), 0).rgb
                                  : texture(sampler2D(bloom, s1), uv.xy).rgb;
  c += around * cb0.scene.y;
  float adapted = texelFetch(sampler2D(exposure, s2), ivec2(0), 0).r;
  float stops = clamp((cb0.scene.x - adapted) * cb0.exposure.y,
                      cb0.exposure.z, cb0.exposure.w);
  c *= exp2(cb0.exposure.x + stops);
  color = vec4(cb0.scene.w > 0.5 ? toDisplay(c) : c, 1.0);
}
