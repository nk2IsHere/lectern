// S1's lighting of a mesh in the vertex and the pixel stages of
// mesh_four_lights. It holds the four selected lights, the spherical
// harmonics, the colour correction and the banded specular of GameApp.exe's
// mesh programs, which read the rows of four_lights_params.glsl.

// F = diag(1, 1, −1): flutter_scene's mirrored frame ↔ the Telltale frame.
vec3 TtFrame(vec3 v) { return vec3(v.x, v.y, -v.z); }

// The 4 slot lights (vs 909 / ps 143): wrap N·L, linear-squared falloff; alpha:
// their Light Color Correction (vs 23: dp4 with sLightColorCorrection).
vec4 TtLights(vec3 p, vec3 n) {
  vec4 dx = materialRow(M_LIGHT_PX) - p.x;
  vec4 dy = materialRow(M_LIGHT_PY) - p.y;
  vec4 dz = materialRow(M_LIGHT_PZ) - p.z;
  vec4 d = sqrt(dx * dx + dy * dy + dz * dz);
  vec4 inv = 1.0 / max(d, vec4(1e-12));
  vec4 diff = clamp((dx * n.x + dy * n.y + dz * n.z) * inv * materialRow(M_LIGHT_WA) +
                        materialRow(M_LIGHT_WB),
                    0.0, 1.0);
  vec4 att = clamp(materialRow(M_LIGHT_INV) * d + materialRow(M_LIGHT_MIN), 0.0, 1.0);
  vec4 w = diff * att * att;
  return vec4(dot(w, materialRow(M_LIGHT_R)), dot(w, materialRow(M_LIGHT_G)),
              dot(w, materialRow(M_LIGHT_B)), dot(w, materialRow(M_LIGHT_CC)));
}

// SH9 in the shader's order (RGBA), clamped to sSHMin; c5 alone without VAR_SH.
vec4 TtSH(vec3 n) {
  if (materialRow(M_SH_MIN).w < 0.5) {
    return materialRow(M_SH0);
  }
  vec4 c = materialRow(M_SH0) + materialRow(M_SH1) * n.y + materialRow(M_SH2) * n.z +
           materialRow(M_SH3) * n.x + materialRow(M_SH4) * n.x * n.y +
           materialRow(M_SH5) * n.y * n.z + materialRow(M_SH6) * n.z * n.z +
           materialRow(M_SH7) * n.x * n.z + materialRow(M_SH8) * (n.x * n.x - n.y * n.y);
  return max(c, vec4(materialRow(M_SH_MIN).rgb, materialRow(M_CC_PARAMS).x));
}

// The light term: slots + (DC for lightmapped, else SH9) + ambient, and
// VERTEX_COLOR adds the vertex colour to the light (rgb only, vs 1534). Its alpha
// (ambient_color.w = Render Color Correction) exempts the pixel from FX Color.
vec4 TtLit(vec3 p, vec3 n, vec3 vc) {
  vec4 sh = materialRow(M_MODE).x > 0.5 ? materialRow(M_SH0) : TtSH(n);
  vec4 l = TtLights(p, n) + sh + materialRow(M_AMBIENT_COLOR);
  if (materialRow(M_MODE).w > 0.5) {
    l.rgb += vc;
  }
  return l;
}

// VAR_COLOR_CORRECTION (ps 22/30/918): after fog, before exposure,
// c += (1 − lit.a)·plane.a·(lum(c)·plane.rgb − c); lum = (0.3, 0.59, 0.11), unclamped.
vec3 TtColorCorrect(vec3 c, float litA) {
  vec4 plane = materialRow(M_COLOR_PLANE);
  float k = (1.0 - litA) * plane.a;
  return c + k * (dot(c, vec3(0.3, 0.59, 0.11)) * plane.rgb - c);
}

// Banded specular (VAR_SPECULAR_LIGHT, S2 §2): sat(sat(R·L̂)·A + B)² · att
// per slot, × the light's specular colour, × the material's colour and
// intensity. No wrap.
vec3 TtSpec(vec3 p, vec3 n, vec3 v) {
  vec3 r = 2.0 * dot(n, v) * n - v;
  vec4 dx = materialRow(M_LIGHT_PX) - p.x;
  vec4 dy = materialRow(M_LIGHT_PY) - p.y;
  vec4 dz = materialRow(M_LIGHT_PZ) - p.z;
  vec4 d = sqrt(dx * dx + dy * dy + dz * dz);
  vec4 rl = clamp((dx * r.x + dy * r.y + dz * r.z) / max(d, vec4(1e-12)), 0.0, 1.0);
  vec4 s = clamp(rl * materialRow(M_SPEC).x + materialRow(M_SPEC).y, 0.0, 1.0);
  vec4 att = clamp(materialRow(M_LIGHT_INV) * d + materialRow(M_LIGHT_MIN), 0.0, 1.0);
  vec4 w = s * s * att * att;
  return vec3(dot(w, materialRow(M_LIGHT_SR)), dot(w, materialRow(M_LIGHT_SG)),
              dot(w, materialRow(M_LIGHT_SB))) *
         materialRow(M_SPEC_COLOR).rgb * materialRow(M_SPEC).z;
}
