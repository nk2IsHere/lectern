// vertex mesh/outline_hull.vert
// The pixel stage of S1's toon outline (formats/telltale/visual/post.md
// "Toon outline"). It writes the silhouette colour, moved toward the invert
// colour by the receivers' occlusion, with fog and the colour correction.
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;
precision mediump float;
precision highp int;
#include "bodies/scene/material_varyings.glsl"
#include "bodies/scene/material_inputs.glsl"
#include "bodies/scene/material_debug.glsl"

in float v_tt_fog;

#include "bodies/outline_params.glsl"

uniform texture2DArray diffuse_map;
uniform sampler s0;
#define diffuse_map_S s0
vec4 diffuseTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][0]);
  return texture(sampler2DArray(diffuse_map, diffuse_map_S), vec3(uv, layer));
}
uniform texture2D tt_occlusion;
uniform sampler s1;
#define tt_occlusion_S s1

// Returns the occlusion of this pixel, the alpha of S1's occlusion buffer
// after FX_OcclusionFilter at the pixel itself (program 22, ps 19, texld at
// (vPos + 0.5)·sBackbufferParams).
float TtShadowOcc() {
  if (material_params.shadow.y < 0.5 || material_params.shadow.x < 0.5) {
    return 0.0;
  }
  // The buffer is the render size (20 / shadow_screen.xy): the texel
  // centre under this pixel.
  vec2 uv = (floor(gl_FragCoord.xy) + 0.5) * material_params.shadow_screen.xy / 20.0;
  return texture(sampler2D(tt_occlusion, tt_occlusion_S), uv).a;
}

// PS 4000/4001/4003/4004: the silhouette colour, VAR_SHADOW's lerp toward the invert
// colour, VAR_FOG (per-vertex amount), VAR_COLOR_CORRECTION, × exposure, max 0; alpha 1
// without VAR_ALPHA;
// ALPHA_TEST kills
// where diffuse.a × vertex alpha ≤ the alpha ref. VAR_ALPHA (misc.w) writes
// that product as the alpha: the program has the set's feature mask, so a
// blended set's hull reads its diffuse alpha
// (ps `oC0.w = tex.a × v1.x`, v1.x = sVertexAlpha × COLOR0.w)
// [ORACLE ep108 cs_slimeTNTTrap_1].
void Surface(inout MaterialInputs material) {
  highp vec2 uv0 = GetUV0();
  vec4 ur = material_params.uv_rot;
  highp vec2 uv = vec2(uv0.x * ur.x + uv0.y * ur.z, uv0.x * ur.y + uv0.y * ur.w) *
                material_params.uv_xform.xy + material_params.uv_xform.zw;
  float a = diffuseTexel(uv).a * GetVertexColor().a * material_params.lm.z;
  if (material_params.outline_on.y > 0.5 && a <= material_params.lm.y) {
    discard;
  }
  vec3 c = mix(material_params.sil_invert.rgb, material_params.sil_color.rgb,
               1.0 - TtShadowOcc() * material_params.shadow_light.w);
  c = mix(c, material_params.fog_color.rgb, v_tt_fog);
  // VAR_COLOR_CORRECTION (PS 4007): after fog, no light-alpha exemption.
  vec4 plane = material_params.color_plane;
  c += plane.a * (dot(c, vec3(0.3, 0.59, 0.11)) * plane.rgb - c);
  c = max(c * material_params.misc.y, vec3(0.0));
  material.base_color = vec4(max(c, vec3(0.0)), material_params.misc.w > 0.5 ? a : 1.0);
  PrepareMaterial(material);
}

vec4 MaterialOutput(MaterialInputs material) {
  // Unlit: output the surface color, premultiplied by alpha.
  return vec4(material.base_color.rgb, 1.0) * material.base_color.a;
}

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  MaterialInputs material = InitMaterialInputs();
  Surface(material);
  vec4 shaded = vec4(0.0);
  if (DebugViewNeedsShaded()) {
    shaded = MaterialOutput(material);
  }
  frag_color = DebugViewOutput(material, shaded);
  // The branch never runs. It keeps every input in the stage's interface.
  if ((gl_FragCoord.x < -1.0 ? 1.0 : 0.0) != 0.0) {
    frag_color.r += (gl_FragCoord.x < -1.0 ? 1.0 : 0.0) * (material_params.outline_on.x +
        diffuseTexel(vec2(0.0)).x +
        texture(sampler2D(tt_occlusion, tt_occlusion_S), vec2(0.0)).x);
  }
}
