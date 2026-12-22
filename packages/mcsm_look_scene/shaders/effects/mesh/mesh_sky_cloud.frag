#version 460 core
// vertex mesh/mesh_clustered.vert
// The pixel stage of a cloud whose surface is one of the game's own, in the
// sky of a build-time mod's look (bodies/look_sky.glsl). The shipped cloud
// fades towards its top. This one is solid and fades at the end of the sky
// alone. Its own texture tints it.
precision highp float;

#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_object.glsl"
#include "bodies/look_sky.glsl"

uniform texture2D Sampler_sMaterialInput1;
uniform sampler s1;
#define Sampler_sMaterialInput1_S s1

layout(location = 0) in vec4 uv; // TEXCOORD0
layout(location = 5) in vec4 world; // TEXCOORD6
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

// The distances across the ground between which the clouds of a sky of 750
// metres end.
const vec2 END = vec2(480.0, 700.0);

void main() {
  vec3 colour = skyCloud(world.xyz, Camera.sCameraPosition) * Camera.sExposure;
  colour *= texture(sampler2D(Sampler_sMaterialInput1, Sampler_sMaterialInput1_S), uv.xy).rgb;
  float alpha = 1.0 - smoothstep(END.x, END.y, length(world.xz - Camera.sCameraPosition.xz));
  o0 = vec4(colour * skyGrain(gl_FragCoord.xy), alpha * Object.sObjectAlpha);
  o1 = vec4(0.0);
}
