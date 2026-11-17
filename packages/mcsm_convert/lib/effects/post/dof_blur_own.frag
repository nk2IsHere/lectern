#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// Our own form of the depth of field's blurs (FX_DepthOfFieldBlurH1x and
// V1x: dof_blur.glsl, dof_blur_v.glsl): the game's arithmetic over the taps
// that can count, which the reach map (dof_reach.frag) and the pixel's own
// circle of confusion tell. Drawn with the game's vertex stage.
precision highp float;
precision highp int;
// BufferCamera
// BufferPost
// TEXTURES
uniform texture2D Mcsm_DofReach; // t2
layout(location = 0) in vec4 psi0;
uvec4 o0 = uvec4(0u);
layout(location = 0) out vec4 pso0;
uvec4 o1 = uvec4(0u);
layout(location = 1) out vec4 pso1;
#define IN_TEXCOORD0 psi0
#define DOF_REACH (texelFetch(Mcsm_DofReach, ivec2(gl_FragCoord.xy) >> 4, 0).DOF_REACH_LANE > 0.0)
// COMMON
// BODY
void main() {
  shaderMain();
  pso0 = uintBitsToFloat(o0);
  pso1 = uintBitsToFloat(o1);
}
