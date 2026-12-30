#version 460
#extension GL_EXT_samplerless_texture_functions : require
// Shows the probes as spheres that have their light on them, for a look at
// the grid. A probe that is off is red. The ray of a pixel goes through the
// grid in steps of half its spacing.
precision highp float;
precision highp int;
#include "Gi/bodies/probe_block.glsl"

#include "Vibrant/bodies/gi_view_block.glsl"

uniform textureBuffer giProbes;
uniform texture2D giIrradiance; // t0
uniform texture2D giDistance; // t1
uniform texture2D depth; // t2
uniform sampler s0;
#define giIrradiance_S s0
#define giDistance_S s0
#define GI_SAMPLER s0
#include "Gi/bodies/gi_probes.glsl"

layout(location = 0) in vec4 uv;
layout(location = 0) out vec4 colour;

void main() {
  vec2 at = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  vec3 ray = cb0.forward.xyz + cb0.right.xyz * at.x + cb0.up.xyz * at.y;
  float scale = length(ray);
  ray /= scale;
  float most = cb0.camera.w > 0.0 ? texelFetch(depth, ivec2(gl_FragCoord.xy), 0).x * cb0.camera.w * scale : 1e5;
  float spacing = cb4.probeOrigin.w, radius = 0.1 * spacing;
  ivec3 c = probeGrid();
  colour = vec4(0.0, 0.0, 0.0, 1.0);
  for (int i = 0; i < 160; i++) {
    float t = float(i) * 0.5 * spacing;
    if (t > most) return;
    ivec3 g = ivec3(round((cb0.camera.xyz + ray * t - cb4.probeOrigin.xyz) / spacing));
    if (any(lessThan(g, ivec3(0))) || any(greaterThanEqual(g, c))) continue;
    int probe = g.x + c.x * (g.y + c.y * g.z);
    bool on = texelFetch(giProbes, probe).w > 0.5;
    float r = on ? radius : 0.4 * radius;
    vec3 from = cb0.camera.xyz - probePosition(probe);
    float b = dot(from, ray), h = b * b - dot(from, from) + r * r;
    if (h <= 0.0 || -b - sqrt(h) < 0.0 || -b - sqrt(h) > most) continue;
    vec3 n = (from + ray * (-b - sqrt(h))) / r;
    vec3 light = textureLod(sampler2D(giIrradiance, s0), probeTexel(probe, n, 8.0, 6.0, cb4.atlas.xy), 0.0).rgb / PI;
    colour = vec4(shown(on ? light : vec3(1.0, 0.0, 0.0)), 0.0);
    return;
  }
}
