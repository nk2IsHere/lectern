#version 460 core

// tt_shadow_occlusion8.frag plus the depth prepass's linear depth (the
// second target; the unpacked depth third): TtShadows' merged pass.
#define TT_OCCLUSION_DEPTH 1
#define TT_OCC_RGBA8 1
#include <shaders/tt_shadow_occlusion.glsl>
