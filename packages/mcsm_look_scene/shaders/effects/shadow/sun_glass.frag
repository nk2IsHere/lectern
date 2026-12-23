#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// The light of the sun behind a pane of glass in a scene that a look lights
// anew, for the pane that is nearest to the sun, and the depth of that pane in
// w. The texels colour the light by their own colour and by how solid they are,
// as in depth/glass.frag.
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;

precision highp float;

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

const vec3 LUMINANCE = vec3(0.3, 0.59, 0.11);

void main() {
  PULL_DEPTH_PARAMS();
  vec4 colour = diffuseTexel(v_texture_coords * material_params.uv_xform.xy + material_params.uv_xform.zw);
  colour.a *= material_params.lm.z;
  // An empty texel is a hole.
  if (colour.a < 0.02) discard;
  float most = max(colour.r, max(colour.g, colour.b));
  vec3 hue = colour.rgb / max(most, 0.001);
  float solid = smoothstep(0.75, 0.95, colour.a);
  vec3 through = mix(vec3(1.0), hue * clamp(0.5 + 0.5 * dot(colour.rgb, LUMINANCE), 0.4, 1.0), min(colour.a * 1.5, 1.0));
  frag_color = vec4(through * (1.0 - solid), gl_FragCoord.z);
}
