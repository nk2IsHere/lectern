// The body of tt_shadow_occlusion.frag, tt_shadow_occlusion8.frag and
// tt_shadow_occlusion8_depth.frag.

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
// Type-5 projectors (Gobo Shadows: effect 49 ProjectedTextureShadow, ps 5630,
// one apply pass per light after the shadow light's in the scene's light
// order, same blend) then write, at their receivers' pixels: inside the
// light's frustum r, g = the G-buffer's encoded normal (s0.xy), b = a =
// gobo.r·Light Intensity; outside it 0 (alpha MAX keeps the rest).
// Non-receivers (and receivers on frames with no casters) keep the clear value
// for g, b, a ("Clear occlusion"); r carries the unpacked depth for every
// drawn pixel, the filter's centre depth (sLinearDepthMap, RT1 of the
// G-buffer). The target is RGBA32F: the stored values are the RGBA8 ones (q8
// below) and a linear read of the packed pair equals one of x + y/255.
// TT_OCC_RGBA8 (Metal, which binds several targets): the exe's layout, r, g
// = the packed pair's bytes, and the unpacked depth in a target of its own
// (frag_centre: the filter's sLinearDepthMap; 0 where nothing is drawn, as
// the clear). RGBA8 + R32F on the mcsm6 engine; all RGBA32F on Flutter's
// (it builds every target of a pass with the first one's format), holding
// the same bytes' values.
// FX_OcclusionFilter (tt_shadow_filter.frag) then blurs a; receivers read the
// result at their own pixel (program 22, ps 19).
//
// Installed as TtMesh's shadow depth surface for that pass only (TtShadows),
// which binds its inputs: TtDepthParams and the diffuse map from the
// material, and for a receiver the atlas, tt_shadow_info (the caster rows
// plus the render camera) and sRandomLookup (other materials: the
// placeholders the material would bind).

precision highp float;

in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

#ifdef TT_OCCLUSION_DEPTH
// The depth prepass's target as a second output (TtShadows' merged pass,
// flutter_scene P15): the linear depth exactly as the prepass's
// TtMesh surface writes it.
layout(location = 0) out vec4 frag_color;
layout(location = 1) out vec4 frag_depth;
#ifdef TT_OCC_RGBA8
layout(location = 2) out vec4 frag_centre;
#endif
uniform TtPrepassInfo {
  vec4 camera_forward;  // xyz: the prepass's camera forward
}
prepass_info;
#elif defined(TT_OCC_RGBA8)
layout(location = 0) out vec4 frag_color;
layout(location = 1) out vec4 frag_centre;
#else
out vec4 frag_color;
#endif

// The members of tt_mesh.fmat's parameter block this pass reads, gathered
// from the material's block per draw (TtShadows, perf plan D).
uniform TtDepthParams {
  vec4 mode;           // z: 1 alpha test, w: 1 vertex colour
  vec4 lm;             // y: alpha ref, z: vertex alpha
  vec4 uv_xform;       // xy scale, zw move (the diffuse texture's keys)
  vec4 shadow;         // x: 1 = the buffer is drawn, y: 1 = receives a
                       // shadow light, 2 = only projectors, z: the first
                       // light's Light Intensity, w: doublesided
  vec4 shadow_light;   // xyz: toward the light (Telltale frame)
  vec4 shadow_screen;  // xy: 20 / screen size, z: tile texels (1024),
                       // w: the projectors received (bit i = projector i)
                       // + 256 × the shadow lights received (bit k =
                       // light k)
}
material_params;

uniform sampler2D diffuse_map;
uniform sampler2D tt_shadow_atlas;
#if defined(TT_OCC_RGBA8) && !defined(TT_INFO_TEXTURE)
// Metal (tt_shadow_occlusion8*.frag): the same rows as a uniform block
// (perf: every pixel reads three rows per caster, the same for the whole
// draw; a uniform read is not a texture fetch). The same float32 values.
uniform TtShadowInfo {
  // The 93 rows read (casters 0..63, the camera, 8 projectors × 2, 12
  // lights), × 4 texels, row-major (the texture's 96 rows don't fit the
  // uniform cap).
  vec4 rows[372];
}
shadow_info;
#else
uniform sampler2D tt_shadow_info;
#endif
uniform sampler2D random_lookup;
uniform sampler2D tt_gobo_map;
// The apply passes' screen tiles (TtShadows._writeTiles, shadow_tiles.dart):
// per map row, 20 × 10 cells of two texels: the cell's rectangle (u0, v0,
// u1, v1; empty when the map has no quad there) and the quad's depth
// max(cell min, a).
uniform sampler2D tt_shadow_tiles;

// Map i (i < kMaxCasters) in row i: texels 0..2 = the sample matrix rows
// u, v, z; texel 3 = (tile x, tile y, the atlas's columns, its rows + 16 ×
// the map's light + 256 × (its cascade + 1)): a type-3 light's caster map
// (cascade −1) or a type-9 light's cascade.
const int kMaxCasters = 64;

// The render camera in tt_shadow_info's row 64: texel 0 = screen right (xyz),
// texel 1 = the planar view depth row, texel 2 = (1/far, casters drawn),
// texel 3 = screen up (xyz).
const int kCameraRow = 64;

// Projector i in rows 65 + 2i and 66 + 2i: texels 0..2 = the flutter_scene
// world → light clip x, y, w rows, texel 3 = (Light Intensity, 1 = drawn this
// frame, 1 = after the shadow light in the light list); then the texture
// matrix (m00, m01, m10, m11) and (m30, m31).
const int kGoboRow = 65;
const int kMaxGobos = 8;

// Shadow light k in row 81 + k: texel 0 = toward the light (Telltale frame)
// and its Light Intensity; texel 1 = (1 for a type-9 light, its Light Shadow
// Max Distance).
const int kLightRow = 81;

// One texel of tt_shadow_info (4 × 96, nearest): texture() at its centre (the
// bundle's legacy GLSL targets have no texel fetch).
vec4 Info(int x, int y) {
#if defined(TT_OCC_RGBA8) && !defined(TT_INFO_TEXTURE)
  return shadow_info.rows[y * 4 + x];
#else
  return texture(tt_shadow_info, (vec2(float(x), float(y)) + 0.5) / vec2(4.0, 96.0));
#endif
}

// F = diag(1, 1, −1): flutter_scene's mirrored frame ↔ the Telltale frame.
vec3 TtFrame(vec3 v) { return vec3(v.x, v.y, -v.z); }

// D3D9 UNORM8 store.
float Q8(float x) { return floor(clamp(x, 0.0, 1.0) * 255.0 + 0.5) / 255.0; }

// One texel of a caster's map (clamped to the tile, as the exe's own
// texture clamps); tile = (x, y, the atlas's columns, rows).
float TtShadowDepth(vec4 tile, vec2 texel) {
  float n = material_params.shadow_screen.z;
  vec2 c = clamp(texel, vec2(0.0), vec2(n - 1.0));
  return texture(tt_shadow_atlas, (tile.xy + (c + 0.5) / n) / tile.zw).r;
}

// D24X8 hardware PCF (VAR_PCF_SAMPLE): a bilinear-weighted 2×2 compare at the
// saturated tap coordinate.
float TtTapLit(vec2 t, vec4 tileXY, float z) {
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

// One map's occlusion: 4 taps rotated by sRandomLookup with the kernel
// k_i = (−sin(iπ/2)·r, cos(iπ/2)·r)/1024, r = 0.375(i + 1); tileXY = (tile x,
// tile y, the atlas's columns, rows), intensity = its light's.
float TtCasterOcc(int i, vec4 p1, float ndl, float intensity, vec4 rnd,
                  vec4 tileXY) {
  vec3 s = vec3(dot(Info(0, i), p1),
                dot(Info(1, i), p1),
                dot(Info(2, i), p1));
  // A pixel whose four taps all leave the tile on one axis (the kernel
  // reaches 1.5/1024) reads only the gutter, which keeps the clear depth 1:
  // every tap is lit, and what the caster adds is 0 (at most a rounding
  // residue far below the 8-bit store's half step). Skipped (perf: most
  // pixels are outside most casters' maps).
  float m = 2.0 / material_params.shadow_screen.z;
  if (s.x < -m || s.x > 1.0 + m || s.y < -m || s.y > 1.0 + m) {
    return 0.0;
  }
  float z = clamp(s.z, 0.0, 1.0);
  float lit = TtTapLit(s.xy + (0.375 / 1024.0) * rnd.zw, tileXY, z) +
              TtTapLit(s.xy + (-0.75 / 1024.0) * rnd.xy, tileXY, z) +
              TtTapLit(s.xy + (-1.125 / 1024.0) * rnd.zw, tileXY, z) +
              TtTapLit(s.xy + (1.5 / 1024.0) * rnd.xy, tileXY, z);
  return 0.25 * (4.0 - lit) * ndl * intensity;
}

// Whether map [i]'s apply pass reaches this pixel: one quad per marked cell
// of the 20 × 10 frustum columns over the cell's rectangle, at the depth
// max(cell min, a) under ZFUNC LESSEQUAL (0x6804e0, 0x6834e0). Off (every
// pixel) when the camera row carries no tangents.
bool TtTileCovers(int i, vec4 p1, float viewDepth) {
  vec4 cam = Info(2, kCameraRow);
  if (cam.z <= 0.0) {
    return true;
  }
  float cx = (dot(Info(0, kCameraRow), p1) / (viewDepth * cam.z) + 1.0) * 10.0;
  float cy = (dot(Info(3, kCameraRow), p1) / (viewDepth * cam.w) + 1.0) * 5.0;
  float col = clamp(floor(cx), 0.0, 19.0);
  float row = clamp(floor(cy), 0.0, 9.0);
  float u = cx - col, v = cy - row;
  vec2 at = vec2((2.0 * (row * 20.0 + col) + 0.5) / 400.0,
                 (float(i) + 0.5) / 64.0);
  vec4 r = texture(tt_shadow_tiles, at);
  vec4 z = texture(tt_shadow_tiles, at + vec2(1.0 / 400.0, 0.0));
  return u >= r.x && u <= r.z && v >= r.y && v <= r.w && viewDepth >= z.x;
}

// Bit [bit] of [mask] (both whole numbers in floats). The half keeps the
// quotient off an integer: Metal's exp2 is not exact (exp2(1) a hair over 2
// made bit 1 of 2 read 0).
bool TtBit(float mask, float bit) {
  return mod(floor((mask + 0.5) / exp2(bit)), 2.0) > 0.5;
}

void main() {
  vec4 d = texture(diffuse_map, v_texture_coords * material_params.uv_xform.xy +
                                    material_params.uv_xform.zw);
  float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
  float a = d.a * va * material_params.lm.z;
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
    discard;
  }
#ifdef TT_OCCLUSION_DEPTH
  float view_depth = -dot(v_viewvector, prepass_info.camera_forward.xyz);
  frag_depth = vec4(view_depth, 0.0, 0.0, 1.0);
#endif
  vec4 p1 = vec4(v_position, 1.0);
  vec4 cam = Info(2, kCameraRow);
  float invFar = cam.x;
  float casters = cam.y;
  vec4 depthRow = Info(1, kCameraRow);
  float depth = dot(depthRow, p1) * invFar;
#ifdef TT_OCC_RGBA8
  frag_centre = vec4(depth, 0.0, 0.0, 1.0);
  frag_color = vec4(0.0);
#else
  frag_color = vec4(depth, 0.0, 0.0, 0.0);
#endif
  vec3 n = normalize(v_normal);
  float screenMask = material_params.shadow_screen.w;
  float lights = floor(screenMask / 256.0);
  bool shadowPass = false;
  if (material_params.shadow.y > 0.5 && material_params.shadow.y < 1.5 &&
      casters > 0.5) {
    vec3 nt = TtFrame(n);
    float viewDepth = dot(depthRow, p1);
    vec4 rnd = texture(random_lookup, gl_FragCoord.xy * material_params.shadow_screen.xy) *
                   2.0 - 1.0;
    float occ = 0.0;
    for (int i = 0; i < kMaxCasters; i++) {
      if (float(i) >= casters) {
        break;
      }
      vec4 tile = Info(3, i);
      float light = mod(floor(tile.w / 16.0), 16.0);
      // The apply passes of the lights the material receives (the per-light
      // stencil bit, 0x6830b0).
      if (!TtBit(lights, light)) {
        continue;
      }
      int row = kLightRow + int(light);
      vec4 l0 = Info(0, row);
      vec4 l1 = Info(1, row);
      // A type-9 light's passes reach only pixels nearer than its Max
      // Distance (the stencil quad at that depth); each of its cascades
      // covers every such pixel (the depth bounds it sets go to the map
      // pass, not the apply: apitrace, Wine oracle).
      if (l1.x > 0.5 && viewDepth > l1.y) {
        continue;
      }
      // Only where one of the map's tile quads lies (a pixel no quad of the
      // light reaches keeps the buffer's clear values, as a non-receiver).
      if (!TtTileCovers(i, p1, viewDepth)) {
        continue;
      }
      // The light's pass writes this pixel's rgb (ONE/ZERO).
      shadowPass = true;
      // The apply pass's N·L: the G-buffer's interpolated vertex normal.
      float ndl = clamp(dot(nt, l0.xyz) + material_params.shadow.w, 0.0, 1.0);
      occ = max(occ, TtCasterOcc(i, p1, ndl, l0.w, rnd,
                                 vec4(tile.xyz, mod(tile.w, 16.0))));
    }
    if (shadowPass) {
    float hi = fract(depth), lo = fract(255.0 * depth);
    vec3 right = Info(0, kCameraRow).xyz;
#ifdef TT_OCC_RGBA8
    frag_color = vec4(Q8(hi - lo / 255.0), Q8(lo), Q8(dot(n, right)), Q8(occ));
#else
    frag_color = vec4(depth, Q8(hi - lo / 255.0) + Q8(lo) / 255.0, Q8(dot(n, right)), Q8(occ));
#endif
    }
  }
  float mask = mod(screenMask, 256.0);
  if (mask > 0.5) {
    // SceneGBuffer's normal (effect 9): the view-space vertex normal,
    // spheremap-encoded, xy = n.xy / sqrt(8·n.z + 8) + 0.5.
    vec3 nv = vec3(dot(n, Info(0, kCameraRow).xyz), dot(n, Info(3, kCameraRow).xyz),
                   -dot(n, depthRow.xyz));
    vec2 enc = nv.xy / sqrt(8.0 * nv.z + 8.0) + 0.5;
#ifdef TT_OCC_RGBA8
    vec2 encQ = vec2(Q8(enc.x), Q8(enc.y));
#else
    float encPacked = Q8(enc.x) + Q8(enc.y) / 255.0;
#endif
    for (int i = 0; i < kMaxGobos; i++) {
      if (!TtBit(mask, float(i))) {
        continue;
      }
      int row = kGoboRow + 2 * i;
      vec4 st = Info(3, row);
      if (st.y < 0.5) {
        continue;
      }
      float cx = dot(Info(0, row), p1);
      float cy = dot(Info(1, row), p1);
      float cw = dot(Info(2, row), p1);
      // ps 5630: inside iff x − w, y − w, −x − w, −y − w are all ≥ 0 (w < 0
      // in front of the light); else 0.
      bool inside = cx - cw >= 0.0 && cy - cw >= 0.0 && -cx - cw >= 0.0 &&
                    -cy - cw >= 0.0;
      float g = 0.0;
#ifdef TT_OCC_RGBA8
      vec2 rg = vec2(0.0);
#else
      float rg = 0.0;
#endif
      if (inside) {
        vec4 m0 = Info(0, row + 1);
        vec2 m1 = Info(1, row + 1).xy;
        vec2 uv = vec2(cx * m0.x + cy * m0.z + m1.x * cw,
                       cx * m0.y + cy * m0.w + m1.y * cw) / cw;
        g = Q8(texture(tt_gobo_map, uv).r * st.x);
#ifdef TT_OCC_RGBA8
        rg = encQ;
#else
        rg = encPacked;
#endif
      }
      // RGB is written ONE/ZERO by every apply pass: the last pass at the
      // pixel wins (a projector before the shadow light in the light list
      // is overwritten by the shadow light's passes); alpha is MAX.
      if (!(shadowPass && st.z < 0.5)) {
#ifdef TT_OCC_RGBA8
        frag_color.rg = rg;
#else
        frag_color.g = rg;
#endif
        frag_color.b = g;
      }
      frag_color.a = max(frag_color.a, g);
    }
  }
}
