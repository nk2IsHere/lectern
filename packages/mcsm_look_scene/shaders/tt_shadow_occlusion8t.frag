#version 460 core

// tt_shadow_occlusion8.frag with the caster rows read from the info texture
// (GLES, where Impeller sets a uniform block member by member and the rows'
// array would pass the stage's uniform limit; TtShadows).
#define TT_OCC_RGBA8 1
#define TT_INFO_TEXTURE 1
#include <shaders/tt_shadow_occlusion.glsl>
