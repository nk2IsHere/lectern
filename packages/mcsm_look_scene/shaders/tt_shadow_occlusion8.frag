#version 460 core

// tt_shadow_occlusion.frag for an RGBA8 occlusion target plus the unpacked
// depth as a second (R32F) output (the mcsm6 engine; TtShadows).
#define TT_OCC_RGBA8 1
#include <shaders/tt_shadow_occlusion.glsl>
