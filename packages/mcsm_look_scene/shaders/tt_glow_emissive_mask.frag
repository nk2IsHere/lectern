#version 460 core

// S1 SceneGlow's emissive variants (ps 3949–3951; formats/telltale/visual/
// post.md "Mask"): g = sGlowIntensity·sVertexAlpha + emissive.r ·
// sMaterialEmissiveIntensity/2, × ⌈sat(diffuse.a − 0.5)⌉ (alpha test) or
// × diffuse.a (variable alpha). Drawn by the glow mask through the engine's
// full vertex stage, whose varyings these match (material_varyings.glsl).

precision highp float;

in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

out vec4 frag_color;

uniform sampler2D emissive_map;
uniform sampler2D diffuse_map;

uniform GlowEmissiveInfo {
  // x: the constant term, y: the emissive scale (I/2),
  // z: 0 plain, 1 alpha test, 2 variable alpha.
  vec4 params;
  // The diffuse texture's UV keys as the colour pass applies them (xy scale,
  // zw move): the alpha the mask is cut by is the frame's, not the atlas's
  // first (a flipbook's Move V).
  vec4 uv_xform;
}
info;

void main() {
  float g = info.params.x +
            texture(emissive_map, v_texture_coords).r * info.params.y;
  vec2 duv = v_texture_coords * info.uv_xform.xy + info.uv_xform.zw;
  if (info.params.z > 1.5) {
    g *= texture(diffuse_map, duv).a;
  } else if (info.params.z > 0.5) {
    g *= ceil(clamp(texture(diffuse_map, duv).a - 0.5, 0.0, 1.0));
  }
  frag_color = vec4(g);
}
