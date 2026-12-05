// S1's lighting of a mesh in the vertex and the pixel stages of
// mesh_four_lights. It holds the four selected lights, the spherical
// harmonics, the colour correction and the banded specular of GameApp.exe's
// mesh programs, which read material_params (four_lights_params.glsl).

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
