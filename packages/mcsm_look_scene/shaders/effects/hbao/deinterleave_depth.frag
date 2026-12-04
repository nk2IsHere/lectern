#version 460 core
// vertex post/screen.vert
// FX_HBAO_DeinterleaveDepth of Minecraft2.exe: four of a block's cells of
// linear depth, each to its own target. The frame's offsets pick which four.
precision highp float;

#include "bodies/post.glsl"
#include "bodies/buffer_hbao.glsl"

layout(constant_id = 0) const float DEINTERLEAVE = 0.0; // values 0 1 2

#include "bodies/hbao_cells.glsl"

uniform texture2D Sampler_sLinearDepthMap;
uniform sampler s0;
#define Sampler_sLinearDepthMap_S s0

layout(location = 0) in vec4 in0;
#define IN_TEXCOORD0 in0
layout(location = 0) out vec4 o0;
layout(location = 1) out vec4 o1;
layout(location = 2) out vec4 o2;
layout(location = 3) out vec4 o3;

float tap(vec2 cell, vec2 offset) {
  vec2 at = (fma(cell, vec2(cellSide()), offset) + 0.5) * HBAO.sFullRes_TexelSize.xy * HBAO.sTargetScale.xy;
  return SAMPLE(Sampler_sLinearDepthMap, at).x;
}

void main() {
  vec2 cell = floor(IN_TEXCOORD0.xy * HBAO.sLayerRes_TexelSize.zw);
  OUT(o0, vec4(tap(cell, HBAO.sDeinterleaving_Offset00)));
  OUT(o1, vec4(tap(cell, HBAO.sDeinterleaving_Offset10)));
  OUT(o2, vec4(tap(cell, HBAO.sDeinterleaving_Offset01)));
  OUT(o3, vec4(tap(cell, HBAO.sDeinterleaving_Offset11)));
}
