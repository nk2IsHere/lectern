// S1's mesh, outline, particle and text programs in flutter_scene's
// material form (its surface and vertex bodies over its shader library):
// the cook's source (tools/mcsm cook/s1_programs.dart).
uniform MaterialParams {
  vec4 mode;
  vec4 lm;
  vec4 misc;
  vec4 diffuse_color;
  vec4 ambient_color;
  vec4 fog_color;
  vec4 fog_params;
  vec4 uv_xform;
  vec4 sh0;
  vec4 sh1;
  vec4 sh2;
  vec4 sh3;
  vec4 sh4;
  vec4 sh5;
  vec4 sh6;
  vec4 sh7;
  vec4 sh8;
  vec4 sh_min;
  vec4 cc_params;
  vec4 color_plane;
  vec4 light_px;
  vec4 light_py;
  vec4 light_pz;
  vec4 light_r;
  vec4 light_g;
  vec4 light_b;
  vec4 light_cc;
  vec4 light_min;
  vec4 light_inv;
  vec4 light_wa;
  vec4 light_wb;
  vec4 light_sr;
  vec4 light_sg;
  vec4 light_sb;
  vec4 spec;
  vec4 spec_color;
  vec4 aux;
  vec4 detail_xform;
  vec4 detail_move;
  vec4 uv_rot;
  vec4 shadow;
  vec4 shadow_light;
  vec4 shadow_screen;
  vec4 shadow_color;
}
material_params;

#define MATERIAL_PARAMS_KEEP_ALIVE (material_params.mode.x)

uniform VertexKeepAlive { vec4 keep_alive; }
vertex_keep_alive;

#define HAS_MATERIAL_VERTEX
#include <material_vertex.glsl>

// Custom interpolants (vertex Vertex() -> fragment Surface()).
out vec4 v_tt_light;
out vec4 v_tt_view;

#line 102

  // --- shared (identical in both stages and both files) ---
  // F = diag(1, 1, −1): flutter_scene's mirrored frame ↔ the Telltale frame.
  vec3 TtFrame(vec3 v) { return vec3(v.x, v.y, -v.z); }

  // The 4 slot lights (vs 909 / ps 143): wrap N·L, linear-squared falloff; alpha:
  // their Light Color Correction (vs 23: dp4 with sLightColorCorrection).
  vec4 TtLights(vec3 p, vec3 n) {
    vec4 dx = material_params.light_px - p.x;
    vec4 dy = material_params.light_py - p.y;
    vec4 dz = material_params.light_pz - p.z;
    vec4 d = sqrt(dx * dx + dy * dy + dz * dz);
    vec4 inv = 1.0 / max(d, vec4(1e-12));
    vec4 diff = clamp((dx * n.x + dy * n.y + dz * n.z) * inv * material_params.light_wa +
                          material_params.light_wb,
                      0.0, 1.0);
    vec4 att = clamp(material_params.light_inv * d + material_params.light_min, 0.0, 1.0);
    vec4 w = diff * att * att;
    return vec4(dot(w, material_params.light_r), dot(w, material_params.light_g),
                dot(w, material_params.light_b), dot(w, material_params.light_cc));
  }

  // SH9 in the shader's order (RGBA), clamped to sSHMin; c5 alone without VAR_SH.
  vec4 TtSH(vec3 n) {
    if (material_params.sh_min.w < 0.5) {
      return material_params.sh0;
    }
    vec4 c = material_params.sh0 + material_params.sh1 * n.y + material_params.sh2 * n.z +
             material_params.sh3 * n.x + material_params.sh4 * n.x * n.y +
             material_params.sh5 * n.y * n.z + material_params.sh6 * n.z * n.z +
             material_params.sh7 * n.x * n.z + material_params.sh8 * (n.x * n.x - n.y * n.y);
    return max(c, vec4(material_params.sh_min.rgb, material_params.cc_params.x));
  }

  // The light term: slots + (DC for lightmapped, else SH9) + ambient, and
  // VERTEX_COLOR adds the vertex colour to the light (rgb only, vs 1534). Its alpha
  // (ambient_color.w = Render Color Correction) exempts the pixel from FX Color.
  vec4 TtLit(vec3 p, vec3 n, vec3 vc) {
    vec4 sh = material_params.mode.x > 0.5 ? material_params.sh0 : TtSH(n);
    vec4 l = TtLights(p, n) + sh + material_params.ambient_color;
    if (material_params.mode.w > 0.5) {
      l.rgb += vc;
    }
    return l;
  }

  // VAR_COLOR_CORRECTION (ps 22/30/918): after fog, before exposure,
  // c += (1 − lit.a)·plane.a·(lum(c)·plane.rgb − c); lum = (0.3, 0.59, 0.11), unclamped.
  vec3 TtColorCorrect(vec3 c, float litA) {
    vec4 plane = material_params.color_plane;
    float k = (1.0 - litA) * plane.a;
    return c + k * (dot(c, vec3(0.3, 0.59, 0.11)) * plane.rgb - c);
  }

  // Banded specular (VAR_SPECULAR_LIGHT, S2 §2): sat(sat(R·L̂)·A + B)² · att
  // per slot, × the light's specular colour, × the material's colour and
  // intensity. No wrap.
  vec3 TtSpec(vec3 p, vec3 n, vec3 v) {
    vec3 r = 2.0 * dot(n, v) * n - v;
    vec4 dx = material_params.light_px - p.x;
    vec4 dy = material_params.light_py - p.y;
    vec4 dz = material_params.light_pz - p.z;
    vec4 d = sqrt(dx * dx + dy * dy + dz * dz);
    vec4 rl = clamp((dx * r.x + dy * r.y + dz * r.z) / max(d, vec4(1e-12)), 0.0, 1.0);
    vec4 s = clamp(rl * material_params.spec.x + material_params.spec.y, 0.0, 1.0);
    vec4 att = clamp(material_params.light_inv * d + material_params.light_min, 0.0, 1.0);
    vec4 w = s * s * att * att;
    return vec3(dot(w, material_params.light_sr), dot(w, material_params.light_sg),
                dot(w, material_params.light_sb)) *
           material_params.spec_color.rgb * material_params.spec.z;
  }
  // --- shared end ---

  // Non-skinned meshes light per vertex (vs 907/909, programs 12–23).
  void Vertex(inout VertexInputs vertex) {
    v_tt_light = TtLit(TtFrame(vertex.world_position), normalize(TtFrame(vertex.world_normal)),
                       vertex.color.rgb);
    // The unit view vector per vertex (VS: nrm(camera − position)); the pixel
    // shader reads it interpolated, not renormalised (ps 18, 1413).
    v_tt_view = vec4(normalize(TtFrame(vertex.camera_position - vertex.world_position)), 0.0);
  }

#include <flutter_scene_unskinned_depth_body.glsl>
