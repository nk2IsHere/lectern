// S1's mesh, outline, particle and text programs in flutter_scene's
// material form (its surface and vertex bodies over its shader library):
// the cook's source (tools/mcsm cook/s1_programs.dart).
#define FLUTTER_SCENE_DEFAULT_FLOAT_PRECISION mediump
precision mediump float;
precision highp int;
#define FLUTTER_SCENE_NO_ENGINE_RADIANCE
#include <material_varyings.glsl>
#include <pbr.glsl>
#include <texture.glsl>
#include <normals.glsl>
#include <material_inputs.glsl>
#include <material_debug.glsl>

// Custom interpolants (vertex Vertex() -> fragment Surface()).
in float v_tt_fog;

uniform MaterialParams {
  highp vec4 outline_on;
  highp vec4 sil_color;
  highp vec4 sil_invert;
  highp vec4 sil_params;
  highp vec4 cam_right;
  highp vec4 cam_up;
  highp vec4 cam_fwd;
  highp vec4 proj;
  highp vec4 lm;
  highp vec4 misc;
  highp vec4 fog_color;
  highp vec4 fog_params;
  highp vec4 shadow;
  highp vec4 shadow_light;
  highp vec4 shadow_screen;
  highp vec4 shadow_color;
  highp vec4 color_plane;
  highp vec4 uv_xform;
  highp vec4 uv_rot;
}
material_params;

uniform FragmentKeepAlive { vec4 keep_alive; }
fragment_keep_alive;

uniform sampler2D diffuse_map;
uniform sampler2D tt_occlusion;

#line 89

  // F = diag(1, 1, −1): flutter_scene's mirrored frame ↔ the Telltale frame.
  vec3 TtFrame(vec3 v) { return vec3(v.x, v.y, -v.z); }


  // The occlusion this pixel gets: S1's occlusion buffer after
  // FX_OcclusionFilter (TtShadows: tt_shadow_occlusion.frag, then
  // tt_shadow_filter.frag), read at the pixel itself (program 22, ps 19:
  // texld at (vPos + 0.5)·sBackbufferParams, RGBA8 alpha).
  float TtShadowOcc() {
    if (material_params.shadow.y < 0.5 || material_params.shadow.x < 0.5) {
      return 0.0;
    }
    // The buffer is the render size (20 / shadow_screen.xy): the texel
    // centre under this pixel.
    vec2 uv = (floor(gl_FragCoord.xy) + 0.5) * material_params.shadow_screen.xy / 20.0;
    return texture(tt_occlusion, uv).a;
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
    float a = texture(diffuse_map, uv).a * GetVertexColor().a * material_params.lm.z;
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
  MaterialInputs material = InitMaterialInputs();
  Surface(material);
  vec4 shaded = vec4(0.0);
  if (DebugViewNeedsShaded()) {
    shaded = MaterialOutput(material);
  }
  frag_color = DebugViewOutput(material, shaded);
  if (fragment_keep_alive.keep_alive.x != 0.0) {
    frag_color.r += fragment_keep_alive.keep_alive.x * (material_params.outline_on.x + texture(diffuse_map, vec2(0.0)).x + texture(tt_occlusion, vec2(0.0)).x);
  }
}
