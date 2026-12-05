#version 460 core
// vertex depth/gbuffer.vert
// The pixel stage of SceneGBuffer of Minecraft2.exe for a material whose
// G-buffer programs read no value of it or the standard block's alpha
// alone. With OUTPUT_DEPTH a second target takes the linear depth. ALPHA
// tests the alpha as the exe's G-buffer stages do, the base texture's alpha
// times the opacity less the cutoff in one fused step or the opacity less
// the cutoff, and discards at or below zero. PULLED reads the base texture
// from its array at the draw's layer. A library form of a custom surface that
// tests the alpha runs the surface, which discards
// (bodies/depth_surface_pixel.glsl).
precision highp float;

// static OUTPUT_DEPTH
// static PULLED
// static ALPHA

layout(location = 0) in vec4 normalMotion;
layout(location = 0) out vec4 gbuffer;
#if OUTPUT_DEPTH
layout(location = 1) in vec4 linearDepth;
layout(location = 1) out vec4 depth;
#endif
#if ALPHA
layout(location = 2) in vec2 alphaUv;
layout(location = 3) flat in vec4 alphaValues;
#if PULLED
uniform texture2DArray Sampler_sMaterialInput0;
#else
uniform texture2D Sampler_sMaterialInput0;
#endif
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0

// The fields of the standard block's bits that the test reads.
const uint BASE = 1u, ALPHA_BASE = 2u, ALPHA_TEST = 4u;
#endif

#ifdef MESH_LIBRARY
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
#if PULLED
    float a = texture(sampler2DArray(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), vec3(alphaUv, alphaValues.w)).w;
#else
    float a = texture(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), alphaUv).w;
#endif
    alpha = fma(a, alphaValues.x, -alphaValues.y);
  }
  if ((bits & ALPHA_TEST) != 0u && 0.0 >= alpha) discard;
#endif
  gbuffer = normalMotion;
#if OUTPUT_DEPTH
  depth = vec4(linearDepth.w);
#endif
}
