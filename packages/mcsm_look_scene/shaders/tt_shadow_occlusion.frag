#version 460 core

// S1's shadow occlusion buffer for TtMesh surfaces (RT10 "Occlusion", RGBA8,
// full size [EXE 0x9836dc..0x983708]), as the G-buffer (effect 9) and the
// per-caster apply passes (effect 48 DirectionalLightShadow_High, program
// 41425 = VAR_PCF_SAMPLE, ps 5610) leave it, drawn forward per pixel from the
// render camera before the colour pass (TtShadows):
//   r, g = the linear depth (view depth / far) packed: x = frc(d) − frc(255d)/255,
//          y = frc(255d), both UNORM8 (a tap reads x + y/255);
//   b    = the view-space vertex normal's x (UNORM8: negatives store 0);
//   a    = occ = MAX over the casters (BLENDOPALPHA MAX) of
//          0.25·Σ(1 − lit_i)·sat(N·L + doublesided)·Light Intensity, UNORM8.
// Non-receivers (and receivers on frames with no casters) keep the clear value
// for g, b, a ("Clear occlusion"); r carries the unpacked depth for every
// drawn pixel, the filter's centre depth (sLinearDepthMap, RT1 of the
// G-buffer). The target is RGBA32F: the stored values are the RGBA8 ones (q8
// below) and a linear read of the packed pair equals one of x + y/255.
// FX_OcclusionFilter (tt_shadow_filter.frag) then blurs a; receivers read the
// result at their own pixel (program 22, ps 19).
//
// Installed as TtMesh's shadow depth surface for that pass only (TtShadows);
// it takes the material's MaterialParams block and samplers like
// tt_shadow_caster.frag, and the caster rows plus the render camera from
// tt_shadow_info.

precision highp float;

in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

out vec4 frag_color;

// A prefix of tt_mesh.fmat's parameter block (vec4 members, std140).
uniform MaterialParams {
  vec4 mode;           // z: 1 alpha test, w: 1 vertex colour
  vec4 lm;             // y: alpha ref, z: vertex alpha
  vec4 misc;
  vec4 diffuse_color;
  vec4 ambient_color;
  vec4 fog_color;
  vec4 fog_params;
  vec4 uv_xform;       // xy scale, zw move (the diffuse texture's keys)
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
  vec4 shadow;         // x: casters, y: 1 = receives, z: Light Intensity, w: doublesided
  vec4 shadow_light;   // xyz: toward the light (Telltale frame)
  vec4 shadow_screen;  // xy: 20 / screen size, z: tile texels (1024)
}
material_params;

uniform FragmentKeepAlive {
  vec4 keep_alive;
}
fragment_keep_alive;

uniform sampler2D diffuse_map;
uniform sampler2D light_map;
uniform sampler2D emissive_map;
uniform sampler2D tt_shadow_atlas;
uniform sampler2D tt_shadow_info;
uniform sampler2D random_lookup;
uniform sampler2D tt_occlusion;

// The render camera in tt_shadow_info's row 15: texel 0 = screen right (xyz),
// texel 1 = the planar view depth row, texel 2 .x = 1/far.
const int kCameraRow = 15;

// One texel of tt_shadow_info (4 × 16, nearest): texture() at its centre (the
// bundle's legacy GLSL targets have no texel fetch).
vec4 Info(int x, int y) {
  return texture(tt_shadow_info, (vec2(float(x), float(y)) + 0.5) / vec2(4.0, 16.0));
}

// F = diag(1, 1, −1): flutter_scene's mirrored frame ↔ the Telltale frame.
vec3 TtFrame(vec3 v) { return vec3(v.x, v.y, -v.z); }

// D3D9 UNORM8 store.
float Q8(float x) { return floor(clamp(x, 0.0, 1.0) * 255.0 + 0.5) / 255.0; }

// One texel of a caster's map (clamped to the tile, as the exe's own
// texture clamps).
float TtShadowDepth(vec2 tileXY, vec2 texel) {
  float n = material_params.shadow_screen.z;
  vec2 c = clamp(texel, vec2(0.0), vec2(n - 1.0));
  return texture(tt_shadow_atlas, (tileXY + (c + 0.5) / n) / 3.0).r;
}

// D24X8 hardware PCF (VAR_PCF_SAMPLE): a bilinear-weighted 2×2 compare at the
// saturated tap coordinate.
float TtTapLit(vec2 t, vec2 tileXY, float z) {
  float n = material_params.shadow_screen.z;
  vec2 tex = clamp(t, 0.0, 1.0) * n - 0.5;
  vec2 b = floor(tex);
  vec2 f = tex - b;
  float s00 = TtShadowDepth(tileXY, b) >= z ? 1.0 : 0.0;
  float s10 = TtShadowDepth(tileXY, b + vec2(1.0, 0.0)) >= z ? 1.0 : 0.0;
  float s01 = TtShadowDepth(tileXY, b + vec2(0.0, 1.0)) >= z ? 1.0 : 0.0;
  float s11 = TtShadowDepth(tileXY, b + vec2(1.0, 1.0)) >= z ? 1.0 : 0.0;
  return mix(mix(s00, s10, f.x), mix(s01, s11, f.x), f.y);
}

// One caster's occlusion: 4 taps rotated by sRandomLookup with the kernel
// k_i = (−sin(iπ/2)·r, cos(iπ/2)·r)/1024, r = 0.375(i + 1).
float TtCasterOcc(int i, vec4 p1, float ndl, vec4 rnd) {
  vec3 s = vec3(dot(Info(0, i), p1),
                dot(Info(1, i), p1),
                dot(Info(2, i), p1));
  vec2 tileXY = Info(3, i).xy;
  float z = clamp(s.z, 0.0, 1.0);
  float lit = TtTapLit(s.xy + (0.375 / 1024.0) * rnd.zw, tileXY, z) +
              TtTapLit(s.xy + (-0.75 / 1024.0) * rnd.xy, tileXY, z) +
              TtTapLit(s.xy + (-1.125 / 1024.0) * rnd.zw, tileXY, z) +
              TtTapLit(s.xy + (1.5 / 1024.0) * rnd.xy, tileXY, z);
  return 0.25 * (4.0 - lit) * ndl * material_params.shadow.z;
}

void main() {
  vec4 d = texture(diffuse_map, v_texture_coords * material_params.uv_xform.xy +
                                    material_params.uv_xform.zw);
  float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
  float a = d.a * va * material_params.lm.z;
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
    discard;
  }
  vec4 p1 = vec4(v_position, 1.0);
  float invFar = Info(2, kCameraRow).x;
  float depth = dot(Info(1, kCameraRow), p1) * invFar;
  frag_color = vec4(depth, 0.0, 0.0, 0.0);
  if (material_params.shadow.y > 0.5 && material_params.shadow.x > 0.5) {
    vec3 n = normalize(v_normal);
    // The apply pass's N·L: the G-buffer's interpolated vertex normal.
    float ndl = clamp(dot(TtFrame(n), material_params.shadow_light.xyz) +
                          material_params.shadow.w,
                      0.0, 1.0);
    vec4 rnd = texture(random_lookup, gl_FragCoord.xy * material_params.shadow_screen.xy) *
                   2.0 - 1.0;
    float occ = 0.0;
    for (int i = 0; i < 9; i++) {
      if (float(i) >= material_params.shadow.x) {
        break;
      }
      occ = max(occ, TtCasterOcc(i, p1, ndl, rnd));
    }
    float hi = fract(depth), lo = fract(255.0 * depth);
    vec3 right = Info(0, kCameraRow).xyz;
    frag_color = vec4(depth, Q8(hi - lo / 255.0) + Q8(lo) / 255.0, Q8(dot(n, right)), Q8(occ));
  }
  if (fragment_keep_alive.keep_alive.x != 0.0) {
    vec2 uv = v_texture_coords;
    frag_color.r += fragment_keep_alive.keep_alive.x *
                    (texture(light_map, uv).r + texture(emissive_map, uv).r +
                     texture(tt_occlusion, uv).r + material_params.misc.x);
  }
}
