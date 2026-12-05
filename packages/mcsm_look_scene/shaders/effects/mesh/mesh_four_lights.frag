// vertex mesh/mesh_four_lights.vert
// The pixel stage of S1's main pass of a mesh, GameApp.exe's mesh programs
// (ps 908 lightmap, 1306 emissive, 143 per pixel, 50 alpha test). It draws
// the surface of bodies/four_lights_surface.glsl and writes its colour in
// gamma space into the scene buffer, as S1 blends in display space. BLEND is
// the material's blend, 0 opaque with alpha to coverage and the receivers'
// occlusion, 1 add and 2 alpha blend.
// static BLEND 0 1 2
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;
precision mediump float;
precision highp int;
#include "bodies/scene/material_varyings.glsl"
#include "bodies/scene/material_inputs.glsl"
#include "bodies/scene/material_debug.glsl"
#if !BLEND
#include "bodies/scene/material_coverage.glsl"
#endif

in vec4 v_tt_light;
in vec4 v_tt_view;

#include "bodies/four_lights_params.glsl"
#include "bodies/four_lights_textures.glsl"
#if !BLEND
uniform texture2D tt_occlusion;
uniform sampler s4;
#define tt_occlusion_S s4
#endif

#include "bodies/four_lights.glsl"

#if !BLEND
// Returns the occlusion of this pixel, the alpha of S1's occlusion buffer
// after FX_OcclusionFilter (shadow/occlusion, then shadow/occlusion_filter)
// at the pixel itself (program 22, ps 19, texld at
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
#endif

#define SURFACE_ALPHA BLEND
#define SURFACE_OCCLUSION (BLEND == 0)
#include "bodies/four_lights_surface.glsl"

vec4 MaterialOutput(MaterialInputs material) {
#if BLEND == 1
  return vec4(material.base_color.rgb * material.base_color.a, 0.0);
#else
  // Unlit: output the surface color, premultiplied by alpha.
  return vec4(material.base_color.rgb, 1.0) * material.base_color.a;
#endif
}

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  MaterialInputs material = InitMaterialInputs();
  Surface(material);
#if !BLEND
  ApplyAlphaToCoverage(material.base_color.a);
  material.base_color.a = 1.0;
#endif
  vec4 shaded = vec4(0.0);
  if (DebugViewNeedsShaded()) {
    shaded = MaterialOutput(material);
  }
  frag_color = DebugViewOutput(material, shaded);
  // The branch never runs. It keeps every input in the stage's interface.
  if ((gl_FragCoord.x < -1.0 ? 1.0 : 0.0) != 0.0) {
    frag_color.r += (gl_FragCoord.x < -1.0 ? 1.0 : 0.0) * (material_params.mode.x +
        diffuseTexel(vec2(0.0)).x + lightTexel(vec2(0.0)).x +
        emissiveTexel(vec2(0.0)).x + auxTexel(vec2(0.0)).x
#if !BLEND
        + texture(sampler2D(tt_occlusion, tt_occlusion_S), vec2(0.0)).x
#endif
    );
  }
}
