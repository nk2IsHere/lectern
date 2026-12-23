#version 460 core
// vertex mesh/mesh_clustered.vert
// The pixel stage of a cloud whose surface is one of the game's own, in the
// sky of a build-time mod's look (bodies/look_sky.glsl). The shipped cloud
// fades towards its top, which this one does only close to the camera and from
// above. Its map over the ground stays, which ends the clouds far away and
// cuts holes into them where the camera flies. Its own texture tints it.
precision highp float;

#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_object.glsl"
#include "bodies/look_sky.glsl"

// The words of the material's values, the metres across the map, its two
// offsets and the factor of the alpha (mcsm_look's sky_effect.dart)
uniform BufferCloud { uvec4 at; } Cloud;
uniform BufferMaterialMain { uvec4 data[3]; } Library;
uniform texture2D Sampler_sMaterialInput1;
uniform sampler s1;
#define Sampler_sMaterialInput1_S s1
uniform texture2D Sampler_sMaterialInput2;
uniform sampler s2;
#define Sampler_sMaterialInput2_S s2

layout(location = 0) in vec4 uv; // TEXCOORD0
layout(location = 5) in vec4 world; // TEXCOORD6
layout(location = 11) in vec4 vertexData; // TEXCOORD1
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

float value(uint at) { return uintBitsToFloat(Library.data[at >> 2u][at & 3u]); }

void main() {
  vec3 colour = skyCloud(world.xyz, Camera.sCameraPosition) * Camera.sExposure;
  colour *= texture(sampler2D(Sampler_sMaterialInput1, Sampler_sMaterialInput1_S), uv.xy).rgb;
  vec2 at = world.xz / value(Cloud.at.x) + vec2(value(Cloud.at.y), value(Cloud.at.z));
  float map = texture(sampler2D(Sampler_sMaterialInput2, Sampler_sMaterialInput2_S), at).x * value(Cloud.at.w);
  map = smoothstep(0.1, 0.6, map);
  float solid = skySolid(world.xyz, Camera.sCameraPosition);
  float alpha = map * mix(clamp(vertexData.w, 0.0, 1.0), 1.0, solid) * Object.sObjectAlpha;
  // The solid clouds write their depth.
  if (alpha < 0.01) discard;
  o0 = vec4(colour * skyGrain(gl_FragCoord.xy), alpha);
  o1 = vec4(0.0);
}
