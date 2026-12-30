#version 460 core
// vertex mesh/mesh_four_lights.vert
// The depth of S1's occlusion pass, drawn before its surfaces: the main
// pass's alpha test (a discard where tex.a · vertex alpha · sVertexAlpha ≤
// alphaRef) and no colour (the pass's blends write nothing). The occlusion
// draws then test equal and write no depth, so the caster loop runs once a
// pixel however many surfaces cover it (perf: with the depth in draw order
// it ran for each covering surface, 6 to 12 ms at 4K on an RTX 4060 Ti).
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

// SOLID has no alpha test. The GPU can then write the depth ahead of the stage.
out vec4 frag_color;

#include "bodies/depth_params.glsl"
#if !SOLID
uniform TtPrepassInfo {
  vec4 camera_forward;  // xyz: the prepass's camera forward
  vec4 clear_way;       // the way that the camera wants to see
  vec4 clear_near;      // (bodies/clear_way.glsl)
}
prepass_info;
#include "bodies/clear_way.glsl"
#endif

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
  frag_color = vec4(0.0);
#if !SOLID
  if (material_params.mode.z > 0.5) {
    vec4 d = diffuseTexel(v_texture_coords * material_params.uv_xform.xy +
                          material_params.uv_xform.zw);
    float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
    if (d.a * va * material_params.lm.z <= material_params.lm.y) {
      discard;
    }
    if (material_params.mode.z > 1.5 && clearsWay(v_viewvector, prepass_info.camera_forward.xyz, prepass_info.clear_way, prepass_info.clear_near, 0.001)) {
      discard;
    }
  }
#endif
}
