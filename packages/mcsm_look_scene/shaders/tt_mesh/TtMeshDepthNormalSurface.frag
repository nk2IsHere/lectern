// S1's mesh, outline, particle and text programs in flutter_scene's
// material form (its surface and vertex bodies over its shader library):
// the cook's source (tools/mcsm cook/s1_programs.dart).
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
#include <material_coverage.glsl>

// Custom interpolants (vertex Vertex() -> fragment Surface()).
in vec4 v_tt_light;
in vec4 v_tt_view;

uniform MaterialParams {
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
}
material_params;

uniform FragmentKeepAlive { vec4 keep_alive; }
fragment_keep_alive;

uniform sampler2D diffuse_map;
uniform sampler2D light_map;
uniform sampler2D emissive_map;
uniform sampler2D aux_map;
uniform sampler2D tt_occlusion;

#line 185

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


  // ps 908 (lightmap), 1306 (emissive), 143 (per pixel), 50 (alpha test);
  // fog after lighting, then exposure; the gamma-space result goes into the
  // scene buffer as is (S1 blends in display space; installTtLook decodes it
  // before tone mapping).
  // The occlusion this pixel gets: S1's occlusion buffer after
  // FX_OcclusionFilter (TtShadows: tt_shadow_occlusion.frag, then
  // tt_shadow_filter.frag), read at the pixel itself (program 22, ps 19:
  // texld at (vPos + 0.5)·sBackbufferParams, RGBA8 alpha).
  float TtShadowOcc() {
    if (material_params.shadow.y < 0.5 || material_params.shadow.x < 0.5) {
      return 0.0;
    }
    // The buffer is the render size (20 / shadow_screen.xy): the texel
    // centre under this pixel.
    vec2 uv = (floor(gl_FragCoord.xy) + 0.5) * material_params.shadow_screen.xy / 20.0;
    return texture(tt_occlusion, uv).a;
  }

  // BUMP_TEXTURE's normal (vs 294 / ps 295), Telltale frame: the vertex
  // shader normalises (world tangent, w) as a 4-vector (unit tangent, |w| = 1:
  // T/√2, and the bitangent (N × T)·w gets 1/2), then
  // n = b·B·(2a − 1) + b·T·(2z − 1) + N·(2g − 1), normalised.
  vec3 TtBumpNormal(vec3 n, vec4 nm) {
    vec4 t = GetWorldTangent();
    vec3 tt = TtFrame(t.xyz);
    vec3 bt = TtFrame(cross(GetWorldNormal(), t.xyz) * t.w);
    float b = material_params.aux.z;
    return normalize(bt * (0.5 * b * (2.0 * nm.a - 1.0)) +
                     tt * (0.70710678 * b * (2.0 * nm.b - 1.0)) + n * (2.0 * nm.g - 1.0));
  }

  void Surface(inout MaterialInputs material) {
    highp vec2 uv0 = GetUV0();
    vec4 ur = material_params.uv_rot;
    highp vec2 uv = vec2(uv0.x * ur.x + uv0.y * ur.z, uv0.x * ur.y + uv0.y * ur.w) *
                  material_params.uv_xform.xy + material_params.uv_xform.zw;
    vec4 d = texture(diffuse_map, uv);
    if (material_params.detail_move.w > 0.5) {
      // DETAIL_TEXTURE (ps 842): the diffuse texel's colour lerps toward the
      // detail texel by detail.a · sDetailAlpha, before the diffuse colour;
      // the alpha stays the diffuse's.
      vec2 du = GetUV1();
      vec4 dx = material_params.detail_xform;
      vec4 dt = texture(aux_map, vec2(du.x * dx.x + du.y * dx.z, du.x * dx.y + du.y * dx.w) +
                                     material_params.detail_move.xy);
      d.rgb = mix(d.rgb, dt.rgb, dt.a * material_params.detail_move.z);
    }
    vec4 vc = material_params.mode.w > 0.5 ? GetVertexColor() : vec4(1.0);
    float a = d.a * vc.a * material_params.lm.z;
    if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
      discard;
    }
    vec3 n = normalize(TtFrame(GetWorldNormal()));
    // The normal map is read at the diffuse UV (ps 295: v0 = sTextureMatrix · uv).
    bool bump = material_params.aux.y > 0.5;
    vec4 nm = bump ? texture(aux_map, uv) : vec4(1.0);
    vec3 nb = bump ? TtBumpNormal(n, nm) : n;
    vec4 lit4 = v_tt_light;
    if (material_params.mode.y > 0.5) {
      lit4 = TtLit(TtFrame(GetWorldPosition()), nb, vc.rgb);
    }
    vec3 lit = lit4.rgb;
    vec3 alb = d.rgb * material_params.diffuse_color.rgb;
    vec3 col;
    if (material_params.mode.x > 0.5) {
      vec4 lm = texture(light_map, material_params.misc.x > 0.5 ? GetUV1() : GetUV0());
      vec3 l = lm.rgb * material_params.lm.x * lm.a;
      // With a normal map the lightmap is × sat(dot(0.57735, normalize(the
      // tangent-space normal))) (ps 1175).
      float lb = 1.0;
      if (bump) {
        float bd = material_params.aux.z;
        vec3 ts = normalize(vec3(2.0 * bd * nm.a - bd, 2.0 * bd * nm.b - bd, 2.0 * nm.g - 1.0));
        lb = clamp((ts.x + ts.y + ts.z) * 0.57735, 0.0, 1.0);
      }
      col = (l * l * lb + lit) * alb;
    } else {
      col = lit * alb;
    }
    col += texture(emissive_map, GetUV0()).rgb * alb * material_params.lm.w;
    if (material_params.spec.w > 0.5) {
      // V and N: the vertex's unit vectors interpolated, not renormalised
      // per pixel (ps 18: v2, v4), as the exe.
      // With a normal map: the bumped normal, × the map's red (ps 299).
      col += TtSpec(TtFrame(GetWorldPosition()), bump ? nb : TtFrame(v_normal), v_tt_view.xyz) *
             (bump ? nm.r : 1.0);
    }
    if (material_params.aux.x > 0.5) {
      // ENV_TEXTURE (ps 655): R = 2(N·V)N − V, env(R.xy·(0.5, −0.5) + 0.5).rgb
      // × env(uv).a × sMaterialSpecularIntensity; added before the shadow
      // lerp, which scales it like the rest (ps 1413).
      // The exe's ps (655, 1413): the interpolated vertex normal and view
      // vector, both unit at the vertices and not renormalised per pixel.
      vec3 v = v_tt_view.xyz;
      vec3 ne = TtFrame(v_normal);
      vec3 r = 2.0 * dot(ne, v) * ne - v;
      vec3 env = texture(aux_map, r.xy * vec2(0.5, -0.5) + 0.5).rgb;
      col += env * texture(aux_map, uv).a * material_params.spec.z;
    }
    // Receivers: lerp(sShadowColor, col, 1 − occ·sMaterialShadowIntensity),
    // before fog (program 22).
    col = mix(material_params.shadow_color.rgb, col,
              1.0 - TtShadowOcc() * material_params.shadow_light.w);
    float depth = dot(-v_viewvector, view_info.camera_forward.xyz);
    float f = clamp((depth - material_params.fog_params.x) * material_params.fog_params.y, 0.0, 1.0) *
              material_params.fog_color.a * material_params.misc.z;
    col = mix(col, material_params.fog_color.rgb, f);
    col = TtColorCorrect(col, lit4.a);
    col = max(col * material_params.misc.y, vec3(0.0));
    material.base_color = vec4(max(col, vec3(0.0)), 1.0);
    PrepareMaterial(material);
  }

uniform DepthNormalInfo {
  vec4 camera_forward;
  vec4 camera_right;
  vec4 camera_up;
  vec4 roughness_uv_transform;
  vec4 roughness_uv_rotation;
}
info;
vec2 DepthSurfaceOctEncode(vec3 n) {
  n /= (abs(n.x) + abs(n.y) + abs(n.z));
  return n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) *
      vec2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
}

void main() {
  MaterialInputs material = InitMaterialInputs();
  Surface(material);
  if (material.base_color.a < 0.5) {
    discard;
  }
  float view_depth = -dot(v_viewvector, info.camera_forward.xyz);
  vec3 n = normalize(material.normal);
  vec3 view_normal = normalize(vec3(
      dot(n, info.camera_right.xyz),
      dot(n, info.camera_up.xyz),
      dot(n, info.camera_forward.xyz)));
  vec2 oct = DepthSurfaceOctEncode(view_normal);
  frag_color = vec4(view_depth, oct.x, oct.y, clamp(material.roughness, 0.0, 1.0));
  if (fragment_keep_alive.keep_alive.x != 0.0) {
    frag_color.r += fragment_keep_alive.keep_alive.x * ((material_params.mode.x + texture(diffuse_map, vec2(0.0)).x + texture(light_map, vec2(0.0)).x + texture(emissive_map, vec2(0.0)).x + texture(aux_map, vec2(0.0)).x + texture(tt_occlusion, vec2(0.0)).x) + view_info.camera_forward.x);
  }
}
