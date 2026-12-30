// The surface of a mesh drawn with four lights, the colour and the alpha of
// GameApp.exe's mesh programs. The alpha is the diffuse texel's times the
// vertex colour's times sVertexAlpha, and the alpha test (mode.z) discards
// the pixel where it is at most the alpha reference. The includer defines
// SURFACE_ALPHA and SURFACE_OCCLUSION. SURFACE_ALPHA 0 writes alpha 1, 1
// tests and writes the alpha where the program has VAR_ALPHA (misc.w) and 2
// tests it always and writes it where the program has VAR_ALPHA.
// SURFACE_OCCLUSION moves a receiver toward the shadow colour by the
// occlusion buffer (TtShadowOcc).

#include "bodies/light_map.glsl"
#include "bodies/clear_way.glsl"

// BUMP_TEXTURE's normal (vs 294 / ps 295), Telltale frame: the vertex
// shader normalises (world tangent, w) as a 4-vector (unit tangent, |w| = 1:
// T/√2, and the bitangent (N × T)·w gets 1/2), then
// n = b·B·(2a − 1) + b·T·(2z − 1) + N·(2g − 1), normalised.
vec3 TtBumpNormal(vec3 n, vec4 nm) {
  vec4 t = GetWorldTangent();
  vec3 tt = TtFrame(t.xyz);
  vec3 bt = TtFrame(cross(GetWorldNormal(), t.xyz) * t.w);
  float b = materialRow(M_AUX).z;
  return normalize(bt * (0.5 * b * (2.0 * nm.a - 1.0)) +
                   tt * (0.70710678 * b * (2.0 * nm.b - 1.0)) + n * (2.0 * nm.g - 1.0));
}

void Surface(inout MaterialInputs material) {
  highp vec2 uv0 = GetUV0();
  vec4 ur = materialRow(M_UV_ROT);
  highp vec2 uv = vec2(uv0.x * ur.x + uv0.y * ur.z, uv0.x * ur.y + uv0.y * ur.w) *
                materialRow(M_UV_XFORM).xy + materialRow(M_UV_XFORM).zw;
  vec4 d = diffuseTexel(uv);
  if (materialRow(M_DETAIL_MOVE).w > 0.5) {
    // DETAIL_TEXTURE (ps 842): the diffuse texel's colour lerps toward the
    // detail texel by detail.a · sDetailAlpha, before the diffuse colour;
    // the alpha stays the diffuse's.
    vec2 du = GetUV1();
    vec4 dx = materialRow(M_DETAIL_XFORM);
    vec4 dt = auxTexel(vec2(du.x * dx.x + du.y * dx.z, du.x * dx.y + du.y * dx.w) +
                                   materialRow(M_DETAIL_MOVE).xy);
    d.rgb = mix(d.rgb, dt.rgb, dt.a * materialRow(M_DETAIL_MOVE).z);
  }
  vec4 vc = materialRow(M_MODE).w > 0.5 ? GetVertexColor() : vec4(1.0);
  #if SURFACE_ALPHA == 1
  // misc.w: the program has VAR_ALPHA (else the pixel shader writes alpha 1).
  float a = materialRow(M_MISC).w > 0.5 ? d.a * vc.a * materialRow(M_LM).z : 1.0;
#else
  float a = d.a * vc.a * materialRow(M_LM).z;
#endif
  if (materialRow(M_MODE).z > 0.5 && a <= materialRow(M_LM).y) {
    discard;
  }
  if (materialRow(M_MODE).z > 1.5 && clearsWay(v_viewvector, view_info.camera_forward.xyz, view_info.clear_way, view_info.clear_near, 0.0)) {
    discard;
  }
  vec3 n = normalize(TtFrame(GetWorldNormal()));
  // The normal map is read at the diffuse UV (ps 295: v0 = sTextureMatrix · uv).
  bool bump = materialRow(M_AUX).y > 0.5;
  vec4 nm = bump ? auxTexel(uv) : vec4(1.0);
  vec3 nb = bump ? TtBumpNormal(n, nm) : n;
  vec4 lit4 = v_tt_light;
  if (materialRow(M_MODE).y > 0.5) {
    lit4 = TtLit(TtFrame(GetWorldPosition()), nb, vc.rgb);
  }
  vec3 lit = lit4.rgb;
  vec3 alb = d.rgb * materialRow(M_DIFFUSE_COLOR).rgb;
  vec3 col;
  if (materialRow(M_MODE).x > 0.5) {
    vec4 lm = lightMapTexel();
    vec3 l = lm.rgb * materialRow(M_LM).x * lm.a;
    // With a normal map the lightmap is × sat(dot(0.57735, normalize(the
    // tangent-space normal))) (ps 1175).
    float lb = 1.0;
    if (bump) {
      float bd = materialRow(M_AUX).z;
      vec3 ts = normalize(vec3(2.0 * bd * nm.a - bd, 2.0 * bd * nm.b - bd, 2.0 * nm.g - 1.0));
      lb = clamp((ts.x + ts.y + ts.z) * 0.57735, 0.0, 1.0);
    }
    col = (l * l * lb + lit) * alb;
  } else {
    col = lit * alb;
  }
  col += emissiveTexel(GetUV0()).rgb * alb * materialRow(M_LM).w;
  if (materialRow(M_SPEC).w > 0.5) {
    // V and N: the vertex's unit vectors interpolated, not renormalised
    // per pixel (ps 18: v2, v4), as the exe.
    // With a normal map: the bumped normal, × the map's red (ps 299).
    col += TtSpec(TtFrame(GetWorldPosition()), bump ? nb : TtFrame(v_normal), v_tt_view.xyz) *
           (bump ? nm.r : 1.0);
  }
  if (materialRow(M_AUX).x > 0.5) {
    // ENV_TEXTURE (ps 655): R = 2(N·V)N − V, env(R.xy·(0.5, −0.5) + 0.5).rgb
    // × env(uv).a × sMaterialSpecularIntensity; added before the shadow
    // lerp, which scales it like the rest (ps 1413).
    // The exe's ps (655, 1413): the interpolated vertex normal and view
    // vector, both unit at the vertices and not renormalised per pixel.
    vec3 v = v_tt_view.xyz;
    vec3 ne = TtFrame(v_normal);
    vec3 r = 2.0 * dot(ne, v) * ne - v;
    vec3 env = auxTexel(r.xy * vec2(0.5, -0.5) + 0.5).rgb;
    col += env * auxTexel(uv).a * materialRow(M_SPEC).z;
  }
#if SURFACE_OCCLUSION
  // Receivers: lerp(sShadowColor, col, 1 − occ·sMaterialShadowIntensity),
  // before fog (program 22).
  col = mix(materialRow(M_SHADOW_COLOR).rgb, col,
            1.0 - TtShadowOcc() * materialRow(M_SHADOW_LIGHT).w);
#endif
  float depth = dot(-v_viewvector, view_info.camera_forward.xyz);
  float f = clamp((depth - materialRow(M_FOG_PARAMS).x) * materialRow(M_FOG_PARAMS).y, 0.0, 1.0) *
            materialRow(M_FOG_COLOR).a * materialRow(M_MISC).z;
  col = mix(col, materialRow(M_FOG_COLOR).rgb, f);
  col = TtColorCorrect(col, lit4.a);
  col = max(col * materialRow(M_MISC).y, vec3(0.0));
#if SURFACE_ALPHA == 0
  material.base_color = vec4(max(col, vec3(0.0)), 1.0);
#elif SURFACE_ALPHA == 1
  material.base_color = vec4(max(col, vec3(0.0)), a);
#else
  // Without VAR_ALPHA (misc.w 0: modes 0 and 3 on the alpha path, Constant
  // Alpha set or Force As Alpha) the program writes alpha 1 (ps 12).
  material.base_color = vec4(
    max(col, vec3(0.0)),
    materialRow(M_MISC).w > 0.5 ? a : 1.0
  );
#endif
  PrepareMaterial(material);
}

