#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex post/screen.vert
// Our own form of FX_DepthOfFieldBlurV1x of Minecraft2.exe, the depth of
// field's vertical blur over the horizontal blur's two results, as
// dof_blur_rows.frag forms the horizontal one.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_post.glsl"

uniform texture2D Sampler_NewDofNearH;
uniform texture2D Sampler_NewDofFarH1x;
uniform texture2D Mcsm_DofReach;
uniform sampler s0;
uniform sampler s1;
#define Sampler_NewDofNearH_S s0
#define Sampler_NewDofFarH1x_S s1

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;

#define DOF_REACH (texelFetch(Mcsm_DofReach, ivec2(gl_FragCoord.xy) >> 4, 0).g > 0.0)
// Depth of field's vertical blur, over the horizontal pass's two results.
// DOF_TAPS as in the horizontal blur (dof_blur.glsl); the near field is read
// only where the horizontal pass can have written it.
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
  float stored = SAMPLE(Sampler_NewDofFarH1x, uv).w;
  float confusion = stored * 2.0 - 1.0;
  float radius = Post.sDofMaxCocRadiusPixels, farRadius = Post.sDofFarBlurRadius, nearRadius = Post.sDofNearBlurRadiusPixels;
  float farScale = farRadius / radius;
  float own = clamp(farScale * confusion * farRadius * 4.0, 0.0, 1.0);
  float texel = Camera.sBackbufferParams.y * Post.sDofResolutionFraction;
  float sigma = max(farRadius * 0.33333334 * (abs(confusion) + 0.0001), 1.0);
  sigma *= sigma;
  float farGauss = inversesqrt(sigma * 6.28318), nearGauss = inversesqrt(nearRadius * 6.28318);

  vec4 nearSum = vec4(0.0);
  vec3 farSum = vec3(0.0);
  float farWeight = 0.0;
  DOF_TAPS(own, confusion, radius, farRadius, nearRadius)
  for (float i = first; i <= last; i += 1.0) {
    vec2 at = uv + vec2(0.0, texel * i);
    vec4 tap = SAMPLE_LOD(Sampler_NewDofFarH1x, at);
    float theirs = tap.w * 2.0 - 1.0;
    float d2 = abs(i) * abs(i);
    float gauss = farGauss * exp2(-d2 / (sigma + sigma) * 1.442695);
    float reach = (abs(i) < farRadius ? 1.0 : 0.0) * (farScale * theirs * farRadius <= 0.25 ? 1.0 : 0.0);
    float common_ = min(abs(confusion), abs(theirs)) * reach;
    float w = own * (1.0 - common_ * gauss) + gauss * common_;
    farWeight += w;
    farSum += tap.rgb * w;

    float nearW = nearGauss * exp2(-d2 / (nearRadius + nearRadius) * 1.442695);
    if (nearInReach) nearSum += SAMPLE_LOD(Sampler_NewDofNearH, at) * (abs(i) < nearRadius ? nearW : 0.0);
  }
  OUT(o0, nearSum);
  OUT(o1, vec4(farSum / max(farWeight, 0.0001), stored));
}
