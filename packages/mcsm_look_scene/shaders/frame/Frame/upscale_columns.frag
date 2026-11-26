#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The render scale's pass along the columns (bodies/upscale.glsl).
#define UPSCALE_COLUMNS
#include "Frame/bodies/upscale.glsl"
