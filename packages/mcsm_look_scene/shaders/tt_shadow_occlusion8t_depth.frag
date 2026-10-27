#version 460 core

// tt_shadow_occlusion8_depth.frag with the caster rows read from the info
// texture (GLES; see tt_shadow_occlusion8t.frag): TtShadows' merged pass.
#define TT_OCCLUSION_DEPTH 1
#define TT_OCC_RGBA8 1
#define TT_INFO_TEXTURE 1
#include <shaders/tt_shadow_occlusion.glsl>
