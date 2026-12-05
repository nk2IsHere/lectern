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

// The members of the material's block that this pass reads, gathered per
// draw from the material's block by the builder.
uniform TtDepthParams {
  vec4 mode;           // z: 1 alpha test, w: 1 vertex colour
  vec4 lm;             // y: alpha ref, z: vertex alpha
  vec4 uv_xform;       // xy scale, zw move (the diffuse texture's keys)
  vec4 shadow;
  vec4 shadow_light;
  vec4 shadow_screen;
}
material_params;

uniform texture2DArray diffuse_map;
uniform sampler s0;
#define diffuse_map_S s0
vec4 diffuseTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][0]);
  return texture(sampler2DArray(diffuse_map, diffuse_map_S), vec3(uv, layer));
}

void main() {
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
