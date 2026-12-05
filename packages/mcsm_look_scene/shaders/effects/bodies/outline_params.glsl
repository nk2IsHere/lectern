// The values of a toon outline's hull, the block MaterialParams that the
// builder packs into the material table in the order of mcsm_look's
// look_outline_plan.dart. PULL_MATERIAL_PARAMS(at) reads them from the
// table at the material's offset in vec4s.
struct PulledMaterialParams {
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
};
PulledMaterialParams material_params;

#define PULL_MATERIAL_PARAMS(at) \
  material_params.outline_on = uintBitsToFloat(pulledMaterials.data[(at) + 0u]); \
  material_params.sil_color = uintBitsToFloat(pulledMaterials.data[(at) + 1u]); \
  material_params.sil_invert = uintBitsToFloat(pulledMaterials.data[(at) + 2u]); \
  material_params.sil_params = uintBitsToFloat(pulledMaterials.data[(at) + 3u]); \
  material_params.cam_right = uintBitsToFloat(pulledMaterials.data[(at) + 4u]); \
  material_params.cam_up = uintBitsToFloat(pulledMaterials.data[(at) + 5u]); \
  material_params.cam_fwd = uintBitsToFloat(pulledMaterials.data[(at) + 6u]); \
  material_params.proj = uintBitsToFloat(pulledMaterials.data[(at) + 7u]); \
  material_params.lm = uintBitsToFloat(pulledMaterials.data[(at) + 8u]); \
  material_params.misc = uintBitsToFloat(pulledMaterials.data[(at) + 9u]); \
  material_params.fog_color = uintBitsToFloat(pulledMaterials.data[(at) + 10u]); \
  material_params.fog_params = uintBitsToFloat(pulledMaterials.data[(at) + 11u]); \
  material_params.shadow = uintBitsToFloat(pulledMaterials.data[(at) + 12u]); \
  material_params.shadow_light = uintBitsToFloat(pulledMaterials.data[(at) + 13u]); \
  material_params.shadow_screen = uintBitsToFloat(pulledMaterials.data[(at) + 14u]); \
  material_params.shadow_color = uintBitsToFloat(pulledMaterials.data[(at) + 15u]); \
  material_params.color_plane = uintBitsToFloat(pulledMaterials.data[(at) + 16u]); \
  material_params.uv_xform = uintBitsToFloat(pulledMaterials.data[(at) + 17u]); \
  material_params.uv_rot = uintBitsToFloat(pulledMaterials.data[(at) + 18u]);
