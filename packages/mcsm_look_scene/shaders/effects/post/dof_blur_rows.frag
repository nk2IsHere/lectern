#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// Our own form of FX_DepthOfFieldBlurH1x of Minecraft2.exe, the depth of
// field's horizontal blur: the game's arithmetic over the taps that can
// count, which the reach map (dof_reach.frag) and the pixel's own circle of
// confusion tell.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_post.glsl"

uniform texture2D Sampler_NewDepthOfFieldHalf;
uniform texture2D Mcsm_DofReach;
uniform sampler s0;
#define Sampler_NewDepthOfFieldHalf_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

#define DOF_REACH (texelFetch(Mcsm_DofReach, ivec2(gl_FragCoord.xy) >> 4, 0).r > 0.0)
// Depth of field's horizontal blur: far field into o1, kept to what is at least
// as blurred as this pixel; near field premultiplied into o0.
//
// DOF_TAPS: the taps of -radius, -radius + 1, … radius the loop takes. The
// game's program takes them all. Ours (DOF_REACH: whether a near pixel
// lies within the near radius of this one, from the reach map) leaves out
// those that add exactly zero: with no far weight of its own a pixel's far
// taps count only inside the far radius, and none at all in focus; the near
// taps count only where a near pixel is in reach.
#ifdef DOF_REACH
#define DOF_TAPS(own, confusion, radius, farRadius, nearRadius) \
  bool nearInReach = DOF_REACH; \
  float span = min(radius, own > 0.0 ? radius : max(confusion != 0.0 ? farRadius : 0.0, nearInReach ? nearRadius : 0.0)); \
  float first = -radius + ceil(radius - span), last = span;
#else
#define DOF_TAPS(own, confusion, radius, farRadius, nearRadius) \
  const bool nearInReach = true; \
  float first = -radius, last = radius;
#endif
void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  float stored = SAMPLE(Sampler_NewDepthOfFieldHalf, uv).w;
  float confusion = stored * 2.0 - 1.0;
  float texel = Camera.sBackbufferParams.x * Post.sDofResolutionFraction;
  float radius = Post.sDofMaxCocRadiusPixels, farRadius = Post.sDofFarBlurRadius, nearRadius = Post.sDofNearBlurRadiusPixels;
  float nearScale = nearRadius / radius, farScale = farRadius / radius;
  float own = clamp(farScale * (confusion * radius) * 4.0, 0.0, 1.0);
  float sigma = max(farRadius * 0.33333334 * (abs(confusion) + 0.0001), 1.0);
  sigma *= sigma;
  float farGauss = inversesqrt(sigma * 6.28318), nearGauss = inversesqrt(nearRadius * 6.28318);

  vec4 nearSum = vec4(0.0);
  vec3 farSum = vec3(0.0);
  float farWeight = 0.0;
  DOF_TAPS(own, confusion, radius, farRadius, nearRadius)
  for (float i = first; i <= last; i += 1.0) {
    vec4 tap = SAMPLE_LOD(Sampler_NewDepthOfFieldHalf, vec2(texel * i, 0.0) + uv);
    float theirs = tap.w * 2.0 - 1.0;
    float scaled = theirs * radius;
    float d2 = abs(i) * abs(i);
    float gauss = farGauss * exp2(-d2 / (sigma + sigma) * 1.442695);
    float reach = (abs(i) < farRadius ? 1.0 : 0.0) * (farScale * scaled <= 0.25 ? 1.0 : 0.0);
    float common_ = min(abs(confusion), abs(theirs)) * reach;
    float w = own * (1.0 - common_ * gauss) + gauss * common_;
    farWeight += w;
    farSum += tap.rgb * w;

    float inNear = abs(i) < nearRadius ? 1.0 : 0.0;
    float nearAlpha = clamp(nearScale * scaled * Post.sDofInvNearBlurRadiusPixels * 4.0, 0.0, 1.0) * inNear;
    float nearW = nearGauss * exp2(-d2 / (nearRadius + nearRadius) * 1.442695) * inNear;
    nearSum += vec4(tap.rgb * nearAlpha, nearAlpha) * nearW;
  }
  OUT(o0, nearSum);
  OUT(o1, vec4(farSum / max(farWeight, 0.0001), stored));
}
