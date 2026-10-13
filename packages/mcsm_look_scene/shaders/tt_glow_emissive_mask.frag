#version 460 core

// S1 SceneGlow's emissive variants (ps 3949–3951; research/2026-10-13
// torch bloom): g = sGlowIntensity·sVertexAlpha + emissive.r ·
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
}
info;

void main() {
  float g = info.params.x +
            texture(emissive_map, v_texture_coords).r * info.params.y;
  if (info.params.z > 1.5) {
    g *= texture(diffuse_map, v_texture_coords).a;
  } else if (info.params.z > 0.5) {
    g *= ceil(clamp(texture(diffuse_map, v_texture_coords).a - 0.5, 0.0, 1.0));
  }
  frag_color = vec4(g);
}
