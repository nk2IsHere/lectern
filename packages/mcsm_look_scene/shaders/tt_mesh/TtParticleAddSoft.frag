// S1's mesh, outline, particle and text programs in flutter_scene's
// material form (its surface and vertex bodies over its shader library):
// the cook's source (tools/mcsm cook/s1_programs.dart).
#define FLUTTER_SCENE_SCENE_DEPTH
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
#include <material_scene_inputs.glsl>

uniform MaterialParams {
  highp vec4 misc;
  highp vec4 fog_color;
  highp vec4 fog_params;
  highp vec4 soft_params;
}
material_params;

uniform FragmentKeepAlive { vec4 keep_alive; }
fragment_keep_alive;

uniform sampler2D diffuse_map;

#line 28


  // ps 3478: c = tex · o0; rgb = lerp(c.rgb, fog, f) · sExposure; a = c.a × the
  // soft fade: sat((sLinearDepthMap − z/far) · 2000), both depths over far. The
  // result is gamma-space, written as is (S1 blends in display space).
  void Surface(inout MaterialInputs material) {
    vec4 c = texture(diffuse_map, GetUV0()) * GetVertexColor();
    // highp: the soft fade scales a depth difference by 2000/far.
    highp float depth = dot(-v_viewvector, view_info.camera_forward.xyz);
    float f = clamp((depth - material_params.fog_params.x) * material_params.fog_params.y, 0.0, 1.0) *
              material_params.fog_color.a * material_params.misc.y;
    vec3 col = mix(c.rgb, material_params.fog_color.rgb, f);
    col = max(col * material_params.misc.x, vec3(0.0));
    highp float soft = clamp((GetSceneDepth(vec2(0.0)) - depth) * material_params.soft_params.x, 0.0, 1.0);
    material.base_color = vec4(max(col, vec3(0.0)), clamp(c.a * soft, 0.0, 1.0));
    PrepareMaterial(material);
  }

vec4 MaterialOutput(MaterialInputs material) {
  // Unlit: output the surface color, premultiplied by alpha.
  return vec4(material.base_color.rgb * material.base_color.a, 0.0);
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
    frag_color.r += fragment_keep_alive.keep_alive.x * (material_params.misc.x + texture(diffuse_map, vec2(0.0)).x + frag_info.scene_inputs.x + texture(scene_depth, vec2(0.0)).x);
  }
}
