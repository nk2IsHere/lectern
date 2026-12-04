#version 460 core
// vertex post/screen.vert
// FX_HBAO_Reinterleave of Minecraft2.exe: the deinterleaved results back
// into one picture. Each pixel reads its layer's cell, or the one layer as
// it is when DEINTERLEAVE is 0.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_hbao.glsl"

layout(constant_id = 0) const float DEINTERLEAVE = 0.0; // values 0 1 2

#include "bodies/hbao_cells.glsl"

uniform texture2D Sampler_sPostInput0;
uniform sampler s0;
#define Sampler_sPostInput0_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;

void main() {
  vec2 uv = IN_TEXCOORD0.xy;
  vec2 at;
  if (DEINTERLEAVE != 0.0) {
    float cell = cellSide();
    vec2 p = floor(uv * HBAO.sFullRes_TexelSize.zw) * (1.0 / cell);
    vec2 cellPart = mix(-fract(abs(p)), fract(abs(p)), greaterThanEqual(p, -p));
    at = fma(cellPart * HBAO.sLayerRes_TexelSize.zw, vec2(cell), floor(uv * HBAO.sLayerRes_TexelSize.zw)) + 0.5;
  } else {
    at = floor(uv * HBAO.sLayerRes_TexelSize.zw) + 0.5;
  }
  OUT(o0, SAMPLE_LOD(Sampler_sPostInput0, at * HBAO.sFullRes_TexelSize.xy));
}
