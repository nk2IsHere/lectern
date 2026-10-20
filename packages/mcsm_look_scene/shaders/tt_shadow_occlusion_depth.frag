#version 460 core

// tt_shadow_occlusion.frag plus the depth prepass's linear depth as a
// second output (TtShadows' merged pass).
#define TT_OCCLUSION_DEPTH 1
#include <shaders/tt_shadow_occlusion.glsl>
