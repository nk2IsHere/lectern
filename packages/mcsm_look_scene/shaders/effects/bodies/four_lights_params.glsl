// The material's values of a mesh drawn with four lights, the block
// MaterialParams that the builder packs into the material table in the order
// of mcsm_look's look_glb.dart. PULL_MATERIAL_PARAMS(at) names the material's
// offset in vec4s, and materialRow reads a row where a stage needs it. A copy of
// all rows at the start took 90 registers of a large pixel stage up to its
// last use, with which a GPU has half as many pixels in work.
#include "bodies/scene/pulled_materials.glsl"

const uint M_MODE = 0u;
const uint M_LM = 1u;
const uint M_MISC = 2u;
const uint M_DIFFUSE_COLOR = 3u;
const uint M_AMBIENT_COLOR = 4u;
const uint M_FOG_COLOR = 5u;
const uint M_FOG_PARAMS = 6u;
const uint M_UV_XFORM = 7u;
const uint M_SH0 = 8u;
const uint M_SH1 = 9u;
const uint M_SH2 = 10u;
const uint M_SH3 = 11u;
const uint M_SH4 = 12u;
const uint M_SH5 = 13u;
const uint M_SH6 = 14u;
const uint M_SH7 = 15u;
const uint M_SH8 = 16u;
const uint M_SH_MIN = 17u;
const uint M_CC_PARAMS = 18u;
const uint M_COLOR_PLANE = 19u;
const uint M_LIGHT_PX = 20u;
const uint M_LIGHT_PY = 21u;
const uint M_LIGHT_PZ = 22u;
const uint M_LIGHT_R = 23u;
const uint M_LIGHT_G = 24u;
const uint M_LIGHT_B = 25u;
const uint M_LIGHT_CC = 26u;
const uint M_LIGHT_MIN = 27u;
const uint M_LIGHT_INV = 28u;
const uint M_LIGHT_WA = 29u;
const uint M_LIGHT_WB = 30u;
const uint M_LIGHT_SR = 31u;
const uint M_LIGHT_SG = 32u;
const uint M_LIGHT_SB = 33u;
const uint M_SPEC = 34u;
const uint M_SPEC_COLOR = 35u;
const uint M_AUX = 36u;
const uint M_DETAIL_XFORM = 37u;
const uint M_DETAIL_MOVE = 38u;
const uint M_UV_ROT = 39u;
const uint M_SHADOW = 40u;
const uint M_SHADOW_LIGHT = 41u;
const uint M_SHADOW_SCREEN = 42u;
const uint M_SHADOW_COLOR = 43u;

uint materialAt;
#define PULL_MATERIAL_PARAMS(at) materialAt = (at)

highp vec4 materialRow(uint row) { return uintBitsToFloat(pulledMaterials.data[materialAt + row]); }
