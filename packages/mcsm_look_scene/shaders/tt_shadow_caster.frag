#version 460 core

// S1's caster pass (SceneShadowMap) for TtMesh casters: the map holds the
// caster's light depth plus D3D9's slope-scaled bias, D3DRS_SLOPESCALEDEPTHBIAS
// = +1.0 and DEPTHBIAS 0 [EXE 0x987e1f..0x987e61; research/2026-10-11/sp3g/
// REPORT-pig-shadow.txt §1.4, §4.2]:
//   written = z + 1.0 · max(|∂z/∂x|, |∂z/∂y|) per map pixel,
// clamped to the depth range. The plane of a triangle's depth is linear, so
// the quad derivatives of gl_FragCoord.z give its exact slope, helper lanes
// included. D3D9 depth-tests the biased value; here the pass's depth test
// keeps the unbiased one (only casters within one slope term of each other
// differ; INFERRED negligible).
//
// Installed as TtMesh's shadow depth surface (materials.dart), in place of the
// generated TtMeshShadowSurface, which writes gl_FragCoord.z: the same inputs
// (the material's MaterialParams block, its samplers, FragmentKeepAlive) and
// the same coverage (TtMesh's alpha test: discard when tex.a · vertex alpha ·
// sVertexAlpha ≤ alphaRef).

precision highp float;

// TtMesh's full vertex stage varyings (material_varyings.glsl order).
in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

out vec4 frag_color;

// A prefix of tt_mesh.fmat's parameter block (vec4 members, std140): the
// material binds its whole block, and only these members are read.
uniform MaterialParams {
  vec4 mode;           // z: 1 alpha test, w: 1 vertex colour
  vec4 lm;             // y: alpha ref, z: vertex alpha
  vec4 misc;
  vec4 diffuse_color;
  vec4 ambient_color;
  vec4 fog_color;
  vec4 fog_params;
  vec4 uv_xform;       // xy scale, zw move (the diffuse texture's keys)
}
material_params;

uniform FragmentKeepAlive {
  vec4 keep_alive;
}
fragment_keep_alive;

// Every TtMesh sampler: the material binds them all, so each must stay in
// the shader (the keep-alive branch below is never taken).
uniform sampler2D diffuse_map;
uniform sampler2D light_map;
uniform sampler2D emissive_map;
uniform sampler2D tt_shadow_atlas;
uniform sampler2D tt_shadow_info;
uniform sampler2D random_lookup;
uniform sampler2D tt_occlusion;

void main() {
  // The slope first: derivatives are undefined after a discard.
  float z = gl_FragCoord.z;
  float m = max(abs(dFdx(z)), abs(dFdy(z)));
  vec4 d = texture(diffuse_map, v_texture_coords * material_params.uv_xform.xy +
                                    material_params.uv_xform.zw);
  float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
  float a = d.a * va * material_params.lm.z;
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
    discard;
  }
  frag_color = vec4(min(z + m, 1.0), 0.0, 0.0, 1.0);
  if (fragment_keep_alive.keep_alive.x != 0.0) {
    vec2 uv = v_texture_coords;
    frag_color.r += fragment_keep_alive.keep_alive.x *
                    (texture(light_map, uv).r + texture(emissive_map, uv).r +
                     texture(tt_shadow_atlas, uv).r + texture(tt_shadow_info, uv).r +
                     texture(random_lookup, uv).r + texture(tt_occlusion, uv).r +
                     material_params.misc.x);
  }
}
