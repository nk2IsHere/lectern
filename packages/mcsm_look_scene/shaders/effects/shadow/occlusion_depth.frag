#version 460 core
// vertex mesh/mesh_four_lights.vert
// The depth of S1's occlusion pass, drawn before its surfaces: the main
// pass's alpha test (a discard where tex.a · vertex alpha · sVertexAlpha ≤
// alphaRef) and no colour (the pass's blends write nothing). The occlusion
// draws then test equal and write no depth, so the caster loop runs once a
// pixel however many surfaces cover it (perf: with the depth in draw order
// it ran for each covering surface, 6 to 12 ms at 4K on an RTX 4060 Ti).
// static LINEAR
// static SOLID
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;

precision highp float;

// The varyings of mesh_four_lights' vertex stage (material_varyings.glsl
// order).
in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

// LINEAR also writes the linear depth, for a set without a surface in the pass.
// SOLID has no alpha test. The GPU can then write the depth ahead of the stage.
#if LINEAR
layout(location = 1) out vec4 frag_depth;
uniform TtPrepassInfo {
  vec4 camera_forward;  // xyz: the prepass's camera forward
}
prepass_info;
#else
out vec4 frag_color;
#endif

#include "bodies/depth_params.glsl"

#include "bodies/pulled_table.glsl"
uniform sampler s0;
#define diffuse_map_S s0
vec4 diffuseTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][0], diffuse_map_S, uv);
}

void main() {
#if !SOLID
  PULL_DEPTH_PARAMS();
#endif
#if LINEAR
  frag_depth = vec4(-dot(v_viewvector, prepass_info.camera_forward.xyz), 0.0, 0.0, 1.0);
#else
  frag_color = vec4(0.0);
#endif
#if !SOLID
  if (material_params.mode.z > 0.5) {
    vec4 d = diffuseTexel(v_texture_coords * material_params.uv_xform.xy +
                          material_params.uv_xform.zw);
    float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
    if (d.a * va * material_params.lm.z <= material_params.lm.y) {
      discard;
    }
  }
#endif
}
