// S1 SceneGlow's emissive variants (ps 3949 to 3951, formats/telltale/visual/
// post.md "Mask"), g = sGlowIntensity·sVertexAlpha + emissive.r ·
// sMaterialEmissiveIntensity/2, × ⌈sat(diffuse.a − 0.5)⌉ with the alpha test
// or × diffuse.a with the variable alpha. The glow mask draws them pulled
// through the vertex stage of mesh_four_lights, with the material's textures
// as texture arrays.
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;

in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

uniform texture2DArray emissive_map;
uniform sampler s0;
#define emissive_map_S s0
uniform texture2DArray diffuse_map;
uniform sampler s1;
#define diffuse_map_S s1
vec4 diffuseTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][0]);
  return texture(sampler2DArray(diffuse_map, diffuse_map_S), vec3(uv, layer));
}
vec4 emissiveTexel(vec2 uv) {
  float layer = float(pulledMaterials.data[vPulledMaterial.z + 0u][2]);
  return texture(sampler2DArray(emissive_map, emissive_map_S), vec3(uv, layer));
}

uniform GlowEmissiveInfo {
  // x: the constant term, y: the emissive scale (I/2),
  // z: 0 plain, 1 alpha test, 2 variable alpha.
  vec4 params;
  // The diffuse texture's UV keys as the colour pass applies them (xy scale,
  // zw move). The alpha that cuts the mask is the frame's, not the atlas's
  // first (a flipbook's Move V).
  vec4 uv_xform;
}
info;

float TtGlowEmissive() {
  float g = info.params.x +
            emissiveTexel(v_texture_coords).r * info.params.y;
  vec2 duv = v_texture_coords * info.uv_xform.xy + info.uv_xform.zw;
  if (info.params.z > 1.5) {
    g *= diffuseTexel(duv).a;
  } else if (info.params.z > 0.5) {
    g *= ceil(clamp(diffuseTexel(duv).a - 0.5, 0.0, 1.0));
  }
  return g;
}
