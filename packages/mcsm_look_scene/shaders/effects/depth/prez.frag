#version 460 core
// vertex depth/prez.vert
// The pixel stage of ScenePreZ of Minecraft2.exe for the standard block's
// alpha. ALPHA tests the alpha as the exe's pre-Z stages do, the base
// texture's alpha times the opacity less the cutoff in one fused step, and
// discards at or below zero. Its target takes that alpha, as the exe's.
// The form without ALPHA writes nothing and the builder draws the plain
// vertex stage without a pixel stage. A library form of a custom surface
// that tests the alpha runs the surface, which discards
// (bodies/depth_surface_pixel.glsl).
precision highp float;

// static ALPHA

#if ALPHA
layout(location = 0) in vec2 alphaUv;
layout(location = 1) flat in vec4 alphaValues;
layout(location = 0) out vec4 target;
uniform texture2D Sampler_sMaterialInput0;
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0

// The fields of the standard block's bits that the test reads.
const uint BASE = 1u, ALPHA_BASE = 2u, ALPHA_TEST = 4u;
#endif

#ifdef MESH_LIBRARY
// The pass draws no pulled form.
#define PULLED 0
#include "bodies/depth_surface_pixel.glsl"
#endif

void main() {
#ifdef LIBRARY_SURFACE
  librarySurfaceAlpha();
#endif
#if ALPHA
  uint bits = floatBitsToUint(alphaValues.z);
  float alpha = alphaValues.x - alphaValues.y;
  if ((bits & (BASE | ALPHA_BASE)) == (BASE | ALPHA_BASE)) {
    float a = texture(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), alphaUv).w;
    alpha = fma(a, alphaValues.x, -alphaValues.y);
  }
  if ((bits & ALPHA_TEST) != 0u && 0.0 >= alpha) discard;
  target = vec4(alpha);
#endif
}
