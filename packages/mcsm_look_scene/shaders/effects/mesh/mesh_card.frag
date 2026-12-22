#version 460 core
// vertex mesh/mesh_clustered.vert
// The pixel stage of a smooth card that fakes the light around a lamp, in the
// look of a build-time mod. It draws the card in whole texels, the texture's
// brightness and the painted alpha at the middle of each. The vertex stage is
// that of the card's own surface.
precision highp float;

#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_object.glsl"

// The texels across the texture, the brightness and the opacity of the card
// and its colour
layout(constant_id = 0) const float STEPS = 0.0;
layout(constant_id = 1) const float BRIGHTNESS = 0.0;
layout(constant_id = 2) const float OPACITY = 0.0;
layout(constant_id = 3) const float RED = 0.0;
layout(constant_id = 4) const float GREEN = 0.0;
layout(constant_id = 5) const float BLUE = 0.0;

uniform texture2D Sampler_sMaterialInput0;
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0

layout(location = 0) in vec4 uv; // TEXCOORD0
layout(location = 11) in vec4 vertexData; // TEXCOORD1
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

void main() {
  vec2 middle = (floor(uv.xy * STEPS) + 0.5) / STEPS;
  // The way to the middle in pixels takes the painted alpha there too.
  vec2 dx = dFdx(uv.xy), dy = dFdy(uv.xy), to = middle - uv.xy;
  float side = dx.x * dy.y - dx.y * dy.x;
  vec2 pixels = abs(side) > 1e-12 ? vec2(to.x * dy.y - to.y * dy.x, to.y * dx.x - to.x * dx.y) / side : vec2(0.0);
  float painted = vertexData.w + dot(pixels, vec2(dFdx(vertexData.w), dFdy(vertexData.w)));

  float level = log2(float(textureSize(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), 0).x) / STEPS);
  vec3 texel = textureLod(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), middle, max(level, 0.0)).rgb;
  float alpha = clamp((1.0 - painted) * OPACITY, 0.0, 1.0) * Object.sObjectAlpha;
  vec3 colour = texel * vec3(RED, GREEN, BLUE) * (BRIGHTNESS * Camera.sExposure);
  o0 = vec4(colour, alpha);
  o1 = vec4(0.25 * dot(texel, vec3(0.3, 0.59, 0.11)), 0.0, 0.0, alpha);
}
