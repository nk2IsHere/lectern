#version 460 core
// vertex mesh/mesh_four_lights.vert
// S1's caster pass (SceneShadowMap) for the casters of the main pass. The
// map holds the light depth plus D3D9's slope-scaled bias
// (SLOPESCALEDEPTHBIAS +1.0, DEPTHBIAS 0, formats/telltale/visual/shadows.md
// "First depth and the slope bias"), z + max(|∂z/∂x|, |∂z/∂y|) clamped to the
// depth range. A triangle's depth is planar, and the quad derivatives of
// gl_FragCoord.z give its exact slope. D3D9 depth-tests the biased value,
// this pass the unbiased one, which changes only casters within one slope
// term ([INF] negligible). The coverage is the main pass's alpha test, a
// discard where tex.a · vertex alpha · sVertexAlpha ≤ alphaRef.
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

out vec4 frag_color;

#include "bodies/depth_params.glsl"

#include "bodies/pulled_table.glsl"
uniform sampler s0;
#define diffuse_map_S s0
vec4 diffuseTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][0], diffuse_map_S, uv);
}

void main() {
  PULL_DEPTH_PARAMS();
  // The slope first: derivatives are undefined after a discard.
  float z = gl_FragCoord.z;
  float m = max(abs(dFdx(z)), abs(dFdy(z)));
  vec4 d = diffuseTexel(v_texture_coords * material_params.uv_xform.xy +
                        material_params.uv_xform.zw);
  float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
  float a = d.a * va * material_params.lm.z;
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
    discard;
  }
  frag_color = vec4(min(z + m, 1.0), 0.0, 0.0, 1.0);
}
