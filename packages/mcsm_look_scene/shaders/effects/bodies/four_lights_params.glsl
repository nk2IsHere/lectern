// The material's values of a mesh drawn with four lights, the block
// MaterialParams that the builder packs into the material table in the order
// of mcsm_look's look_glb.dart. PULL_MATERIAL_PARAMS(at) reads them from the
// table at the material's offset in vec4s.
struct PulledMaterialParams {
  highp vec4 mode;
  highp vec4 lm;
  highp vec4 misc;
  highp vec4 diffuse_color;
  highp vec4 ambient_color;
  highp vec4 fog_color;
  highp vec4 fog_params;
  highp vec4 uv_xform;
  highp vec4 sh0;
  highp vec4 sh1;
  highp vec4 sh2;
  highp vec4 sh3;
  highp vec4 sh4;
  highp vec4 sh5;
  highp vec4 sh6;
  highp vec4 sh7;
  highp vec4 sh8;
  highp vec4 sh_min;
  highp vec4 cc_params;
  highp vec4 color_plane;
  highp vec4 light_px;
  highp vec4 light_py;
  highp vec4 light_pz;
  highp vec4 light_r;
  highp vec4 light_g;
  highp vec4 light_b;
  highp vec4 light_cc;
  highp vec4 light_min;
  highp vec4 light_inv;
  highp vec4 light_wa;
  highp vec4 light_wb;
  highp vec4 light_sr;
  highp vec4 light_sg;
  highp vec4 light_sb;
  highp vec4 spec;
  highp vec4 spec_color;
  highp vec4 aux;
  highp vec4 detail_xform;
  highp vec4 detail_move;
  highp vec4 uv_rot;
  highp vec4 shadow;
  highp vec4 shadow_light;
  highp vec4 shadow_screen;
  highp vec4 shadow_color;
};
PulledMaterialParams material_params;

#define PULL_MATERIAL_PARAMS(at) \
  material_params.mode = uintBitsToFloat(pulledMaterials.data[(at) + 0u]); \
  material_params.lm = uintBitsToFloat(pulledMaterials.data[(at) + 1u]); \
  material_params.misc = uintBitsToFloat(pulledMaterials.data[(at) + 2u]); \
  material_params.diffuse_color = uintBitsToFloat(pulledMaterials.data[(at) + 3u]); \
  material_params.ambient_color = uintBitsToFloat(pulledMaterials.data[(at) + 4u]); \
  material_params.fog_color = uintBitsToFloat(pulledMaterials.data[(at) + 5u]); \
  material_params.fog_params = uintBitsToFloat(pulledMaterials.data[(at) + 6u]); \
  material_params.uv_xform = uintBitsToFloat(pulledMaterials.data[(at) + 7u]); \
  material_params.sh0 = uintBitsToFloat(pulledMaterials.data[(at) + 8u]); \
  material_params.sh1 = uintBitsToFloat(pulledMaterials.data[(at) + 9u]); \
  material_params.sh2 = uintBitsToFloat(pulledMaterials.data[(at) + 10u]); \
  material_params.sh3 = uintBitsToFloat(pulledMaterials.data[(at) + 11u]); \
  material_params.sh4 = uintBitsToFloat(pulledMaterials.data[(at) + 12u]); \
  material_params.sh5 = uintBitsToFloat(pulledMaterials.data[(at) + 13u]); \
  material_params.sh6 = uintBitsToFloat(pulledMaterials.data[(at) + 14u]); \
  material_params.sh7 = uintBitsToFloat(pulledMaterials.data[(at) + 15u]); \
  material_params.sh8 = uintBitsToFloat(pulledMaterials.data[(at) + 16u]); \
  material_params.sh_min = uintBitsToFloat(pulledMaterials.data[(at) + 17u]); \
  material_params.cc_params = uintBitsToFloat(pulledMaterials.data[(at) + 18u]); \
  material_params.color_plane = uintBitsToFloat(pulledMaterials.data[(at) + 19u]); \
  material_params.light_px = uintBitsToFloat(pulledMaterials.data[(at) + 20u]); \
  material_params.light_py = uintBitsToFloat(pulledMaterials.data[(at) + 21u]); \
  material_params.light_pz = uintBitsToFloat(pulledMaterials.data[(at) + 22u]); \
  material_params.light_r = uintBitsToFloat(pulledMaterials.data[(at) + 23u]); \
  material_params.light_g = uintBitsToFloat(pulledMaterials.data[(at) + 24u]); \
  material_params.light_b = uintBitsToFloat(pulledMaterials.data[(at) + 25u]); \
  material_params.light_cc = uintBitsToFloat(pulledMaterials.data[(at) + 26u]); \
  material_params.light_min = uintBitsToFloat(pulledMaterials.data[(at) + 27u]); \
  material_params.light_inv = uintBitsToFloat(pulledMaterials.data[(at) + 28u]); \
  material_params.light_wa = uintBitsToFloat(pulledMaterials.data[(at) + 29u]); \
  material_params.light_wb = uintBitsToFloat(pulledMaterials.data[(at) + 30u]); \
  material_params.light_sr = uintBitsToFloat(pulledMaterials.data[(at) + 31u]); \
  material_params.light_sg = uintBitsToFloat(pulledMaterials.data[(at) + 32u]); \
  material_params.light_sb = uintBitsToFloat(pulledMaterials.data[(at) + 33u]); \
  material_params.spec = uintBitsToFloat(pulledMaterials.data[(at) + 34u]); \
  material_params.spec_color = uintBitsToFloat(pulledMaterials.data[(at) + 35u]); \
  material_params.aux = uintBitsToFloat(pulledMaterials.data[(at) + 36u]); \
  material_params.detail_xform = uintBitsToFloat(pulledMaterials.data[(at) + 37u]); \
  material_params.detail_move = uintBitsToFloat(pulledMaterials.data[(at) + 38u]); \
  material_params.uv_rot = uintBitsToFloat(pulledMaterials.data[(at) + 39u]); \
  material_params.shadow = uintBitsToFloat(pulledMaterials.data[(at) + 40u]); \
  material_params.shadow_light = uintBitsToFloat(pulledMaterials.data[(at) + 41u]); \
  material_params.shadow_screen = uintBitsToFloat(pulledMaterials.data[(at) + 42u]); \
  material_params.shadow_color = uintBitsToFloat(pulledMaterials.data[(at) + 43u]);
