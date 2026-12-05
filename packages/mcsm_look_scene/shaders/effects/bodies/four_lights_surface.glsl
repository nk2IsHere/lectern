// The surface of a mesh drawn with four lights, the colour and the alpha of
// GameApp.exe's mesh programs. The alpha is the diffuse texel's times the
// vertex colour's times sVertexAlpha, and the alpha test (mode.z) discards
// the pixel where it is at most the alpha reference. The includer defines
// SURFACE_ALPHA and SURFACE_OCCLUSION. SURFACE_ALPHA 0 writes alpha 1, 1
// tests and writes the alpha where the program has VAR_ALPHA (misc.w) and 2
// tests it always and writes it where the program has VAR_ALPHA.
// SURFACE_OCCLUSION moves a receiver toward the shadow colour by the
// occlusion buffer (TtShadowOcc).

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
  vec4 d = diffuseTexel(uv);
  if (material_params.detail_move.w > 0.5) {
    // DETAIL_TEXTURE (ps 842): the diffuse texel's colour lerps toward the
    // detail texel by detail.a · sDetailAlpha, before the diffuse colour;
    // the alpha stays the diffuse's.
    vec2 du = GetUV1();
    vec4 dx = material_params.detail_xform;
    vec4 dt = auxTexel(vec2(du.x * dx.x + du.y * dx.z, du.x * dx.y + du.y * dx.w) +
                                   material_params.detail_move.xy);
    d.rgb = mix(d.rgb, dt.rgb, dt.a * material_params.detail_move.z);
  }
  vec4 vc = material_params.mode.w > 0.5 ? GetVertexColor() : vec4(1.0);
  #if SURFACE_ALPHA == 1
  // misc.w: the program has VAR_ALPHA (else the pixel shader writes alpha 1).
  float a = material_params.misc.w > 0.5 ? d.a * vc.a * material_params.lm.z : 1.0;
#else
  float a = d.a * vc.a * material_params.lm.z;
#endif
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
    discard;
  }
  vec3 n = normalize(TtFrame(GetWorldNormal()));
  // The normal map is read at the diffuse UV (ps 295: v0 = sTextureMatrix · uv).
  bool bump = material_params.aux.y > 0.5;
  vec4 nm = bump ? auxTexel(uv) : vec4(1.0);
  vec3 nb = bump ? TtBumpNormal(n, nm) : n;
  vec4 lit4 = v_tt_light;
  if (material_params.mode.y > 0.5) {
    lit4 = TtLit(TtFrame(GetWorldPosition()), nb, vc.rgb);
  }
  vec3 lit = lit4.rgb;
  vec3 alb = d.rgb * material_params.diffuse_color.rgb;
  vec3 col;
  if (material_params.mode.x > 0.5) {
    vec4 lm = lightTexel(material_params.misc.x > 0.5 ? GetUV1() : GetUV0());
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
  col += emissiveTexel(GetUV0()).rgb * alb * material_params.lm.w;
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
    vec3 env = auxTexel(r.xy * vec2(0.5, -0.5) + 0.5).rgb;
    col += env * auxTexel(uv).a * material_params.spec.z;
  }
#if SURFACE_OCCLUSION
  // Receivers: lerp(sShadowColor, col, 1 − occ·sMaterialShadowIntensity),
  // before fog (program 22).
  col = mix(material_params.shadow_color.rgb, col,
            1.0 - TtShadowOcc() * material_params.shadow_light.w);
#endif
  float depth = dot(-v_viewvector, view_info.camera_forward.xyz);
  float f = clamp((depth - material_params.fog_params.x) * material_params.fog_params.y, 0.0, 1.0) *
            material_params.fog_color.a * material_params.misc.z;
  col = mix(col, material_params.fog_color.rgb, f);
  col = TtColorCorrect(col, lit4.a);
  col = max(col * material_params.misc.y, vec3(0.0));
#if SURFACE_ALPHA == 0
  material.base_color = vec4(max(col, vec3(0.0)), 1.0);
#elif SURFACE_ALPHA == 1
  material.base_color = vec4(max(col, vec3(0.0)), a);
#else
  // Without VAR_ALPHA (misc.w 0: modes 0 and 3 on the alpha path, Constant
  // Alpha set or Force As Alpha) the program writes alpha 1 (ps 12).
  material.base_color = vec4(
    max(col, vec3(0.0)),
    material_params.misc.w > 0.5 ? a : 1.0
  );
#endif
  PrepareMaterial(material);
}

