#version 460 core
// vertex post/radial_blur.vert
// FX_RadialBlur of Minecraft2.exe.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_camera.glsl"
#include "bodies/buffer_post.glsl"

uniform texture2D Sampler_sPostInput0;
uniform sampler s0;
#define Sampler_sPostInput0_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// A zoom blur toward the centre: sixteen taps scaled in from the pixel by
// steps of a 150th of the blur's scale, averaged, then tinted toward its
// luminance and back to the buffer's range.
const float STEP[15] = float[15](0.0066666673, 0.013333335, 0.020000001, 0.02666667, 0.033333335,
  0.040000003, 0.046666667, 0.05333334, 0.060000002, 0.06666667, 0.07333334, 0.080000006,
  0.086666666, 0.093333334, 0.1);

vec3 tap(float scale) {
  return SAMPLE(Sampler_sPostInput0, fma(IN_TEXCOORD0.zw, vec2(scale), vec2(0.5))).rgb;
}

void main() {
  float e = Camera.sBufferToExposedColor;
  vec3 sum = tap(fma(Post.sRadialBlurScale, -STEP[0], 1.0)) * e;
  sum = fma(SAMPLE(Sampler_sPostInput0, IN_TEXCOORD0.zw + 0.5).rgb, vec3(e), sum);
  for (int k = 1; k < 15; k++) {
    sum = fma(tap(fma(Post.sRadialBlurScale, -STEP[k], 1.0)), vec3(e), sum);
  }
  vec3 c = sum * 0.0625;
  float l = fma(0.11, c.z, fma(0.59, c.y, 0.3 * c.x));
  c = fma(vec3(Post.sRadialBlurTint.w), fma(vec3(l), Post.sRadialBlurTint.xyz, -c), c);
  OUT(o0, vec4(c * Camera.sExposedColorToBuffer, 1.0));
}
