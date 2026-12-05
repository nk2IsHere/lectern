// vertex mesh/mesh_four_lights.vert
// The glow mask's sets without a glow or an emissive term, a flat colour
// (flutter_scene's mask program). The stage reads no varyings.
#define FLUTTER_SCENE_NO_VIEW_INFO
#include "bodies/scene/material_varyings.glsl"

uniform MaskInfo {
  // The set's glow in every channel. Alpha 1 where the glow is 0.
  vec4 color;
}
mask_info;

void main() {
  frag_color = mask_info.color;
}
