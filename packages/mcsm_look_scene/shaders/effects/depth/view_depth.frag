// vertex mesh/mesh_four_lights.vert
// S1's linear depth of an opaque mesh for the depth of field and the glow
// mask's alpha path. It writes the depth along the camera's forward axis
// where the surface of the main pass keeps the pixel.
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;
precision mediump float;
precision highp int;
#include "bodies/scene/material_varyings.glsl"
#include "bodies/scene/material_inputs.glsl"

in vec4 v_tt_light;
in vec4 v_tt_view;

#include "bodies/four_lights_params.glsl"
#include "bodies/four_lights_textures.glsl"
#include "bodies/four_lights.glsl"

#define SURFACE_ALPHA 0
#define SURFACE_OCCLUSION 0
#include "bodies/four_lights_surface.glsl"

uniform DepthInfo {
  vec4 camera_forward;
}
depth_info;

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  MaterialInputs material = InitMaterialInputs();
  Surface(material);
  if (material.base_color.a < 0.5) {
    discard;
  }
  float view_depth = -dot(v_viewvector, depth_info.camera_forward.xyz);
  frag_color = vec4(view_depth, 0.0, 0.0, 1.0);
  // The branch never runs. It keeps every input in the stage's interface.
  if ((gl_FragCoord.x < -1.0 ? 1.0 : 0.0) != 0.0) {
    frag_color.r += (gl_FragCoord.x < -1.0 ? 1.0 : 0.0) * ((material_params.mode.x +
        diffuseTexel(vec2(0.0)).x + lightTexel(vec2(0.0)).x +
        emissiveTexel(vec2(0.0)).x + auxTexel(vec2(0.0)).x) +
        view_info.camera_forward.x);
  }
}
