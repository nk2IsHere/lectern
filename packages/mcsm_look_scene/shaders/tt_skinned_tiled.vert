#version 460 core
#ifdef IMPELLER_TARGET_VULKAN
#extension GL_ARB_shader_viewport_layer_array : require
#endif

// The shadow maps' instanced skinned draw (TtShadows, perf3): one draw of a
// mesh for the casters of up to 16 atlas tiles. Each instance names its
// skin's first matrix in the frame's joint pool (flutter_scene P36) and its
// tile's viewport; the tile's light matrix comes from TileInfo by that
// index, in place of FrameInfo's camera transform. The rest is
// flutter_scene's skinned body, the vertex stage each caster drew with on
// its own.

// x: the skin's first matrix in the joint pool, y: the viewport (0..15).
in vec4 instance_skin;

uniform TileInfo {
  mat4 tile_camera[16];
}
tile_info;

// mcsm_viewport_index is declared by the body (after the varyings, so their
// locations match the fragment stages').
#define SKIN_JOINT_BASE instance_skin.x
#define SKIN_JOINT_BASE_SET 1
#define SKIN_CAMERA_TRANSFORM tile_info.tile_camera[int(instance_skin.y)]
#define SKIN_VIEW_INDEX instance_skin.y
#include <material_vertex.glsl>
#include <flutter_scene_skinned_body.glsl>
