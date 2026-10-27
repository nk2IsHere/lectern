#version 460 core

// The G-buffer pass's instanced skinned draw (TtShadows, perf3): one draw of
// a mesh for several agents, each instance naming its skin's first matrix
// in the frame's joint pool (flutter_scene P36). The rest is flutter_scene's
// skinned body, the vertex stage each item drew with on its own.

// x: the skin's first matrix in the joint pool.
in vec4 instance_skin;

#define SKIN_JOINT_BASE instance_skin.x
#define SKIN_JOINT_BASE_SET 1
#include <material_vertex.glsl>
#include <flutter_scene_skinned_body.glsl>
