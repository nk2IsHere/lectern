#version 460 core
// vertex post/screen.vert
// FX_HBAOBlurHorizontalNarrow to FX_HBAOBlurVerticalExtraWide of
// Minecraft2.exe: one axis of ambient occlusion's depth-aware blur. Taps
// either side are weighted by distance and by how far their depth is from
// this pixel's. WIDTH 0 to 3 is medium, narrow, wide and extra wide, the
// number of taps and their distances. VERTICAL blurs the columns and leaves
// occlusion, not visibility.
precision highp float;

#include "bodies/effect.glsl"
#include "bodies/post.glsl"
#include "bodies/buffer_hbao.glsl"

layout(constant_id = 0) const float VERTICAL = 0.0;
layout(constant_id = 1) const float WIDTH = 0.0; // values 0 1 2 3

uniform texture2D Sampler_sPostInput0;
uniform sampler s0;
#define Sampler_sPostInput0_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

// Each tap's distance in steps and its distance falloff, one side's.
const float OFFSET2[2] = float[2](1.0, 2.5);
const float OFFSET3[3] = float[3](1.0, 2.0, 3.5);
const float OFFSET4[4] = float[4](1.0, 2.0, 3.5, 5.5);
const float FALLOFF_MEDIUM[2] = float[2](0.22222222, 0.8888889);
const float FALLOFF_NARROW[2] = float[2](0.5, 2.0);
const float FALLOFF_WIDE[3] = float[3](0.125, 0.5, 1.125);
const float FALLOFF_EXTRA_WIDE[4] = float[4](0.08, 0.32, 0.71999997, 2.0);

int taps() { return WIDTH == 3.0 ? 4 : WIDTH == 2.0 ? 3 : 2; }

float offset(int i) {
  return WIDTH == 3.0 ? OFFSET4[i] : WIDTH == 2.0 ? OFFSET3[i] : OFFSET2[i];
}

float falloff(int i) {
  return WIDTH == 3.0   ? FALLOFF_EXTRA_WIDE[i]
         : WIDTH == 2.0 ? FALLOFF_WIDE[i]
         : WIDTH == 1.0 ? FALLOFF_NARROW[i]
                        : FALLOFF_MEDIUM[i];
}

vec2 axis(float d) { return FEATURE(VERTICAL) ? vec2(0.0, d) : vec2(d, 0.0); }

float weight(float depth, float centre, float falloff) {
  float d = (depth - centre) * HBAO.sProjectionParams.z * HBAO.sBlurSharpness;
  return exp2(fma(-d, d, -falloff));
}

void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec3 c = SAMPLE_LOD(Sampler_sPostInput0, uv).xyw;
  float centre = fma(c.y, 0.003921569, c.x);
  float step = (FEATURE(VERTICAL) ? HBAO.sBlurScreenParams.w : HBAO.sHBAOScreenParams.z) - 1.0;
  float sum = c.z, total = 1.0;
  int n = taps();
  for (int side = 0; side < 2; side++) {
    for (int i = 0; i < n; i++) {
      float at = side == 0 ? -(step * offset(i)) : step * offset(i);
      vec3 t = SAMPLE_LOD(Sampler_sPostInput0, uv + axis(at)).xyw;
      float w = weight(fma(t.y, 0.003921569, t.x), centre, falloff(i));
      sum = fma(w, t.z, sum);
      total += w;
    }
  }
  OUT(o0, vec4(c.xy, 1.0, FEATURE(VERTICAL) ? 1.0 - sum / total : sum / total));
}
