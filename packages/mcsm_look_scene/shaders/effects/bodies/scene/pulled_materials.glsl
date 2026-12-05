// The frame's material table of a pulled pass, rows of vec4s.
#ifndef PULLED_MATERIALS_GLSL_
#define PULLED_MATERIALS_GLSL_
layout(std430) readonly buffer RawPulledMaterials { uvec4 data[]; } pulledMaterials;
#endif
