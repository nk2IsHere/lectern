#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// S1's shadow occlusion buffer of the main pass's surfaces (RT10
// "Occlusion", formats/telltale/visual/shadows.md "The occlusion buffer"), as
// the G-buffer and the per-caster apply passes leave it, drawn forward per
// pixel from the render camera before the colour pass. The pass reads the
// material's depth parameters from the material table and binds the diffuse
// map, and for a receiver the atlas, TtShadowInfo and sRandomLookup, for
// others stand-ins.

// The exe's layout of the buffer:
//   r, g = the bytes of the linear depth (view depth / far) packed:
//          x = frc(d) − frc(255d)/255, y = frc(255d) (a tap reads x + y/255);
//   b    = the view-space vertex normal's x (UNORM8: negatives store 0);
//   a    = occ = MAX over the casters of
//          0.25·Σ(1 − lit_i)·sat(N·L + doublesided)·Light Intensity, UNORM8.
// Type-5 projectors then write at their receivers' pixels: inside the light's
// frustum r, g = the encoded normal, b = a = gobo.r·Light Intensity, else 0.
// Non-receivers keep the clear value for g, b and a. The unpacked depth, the
// filter's centre depth, goes into a target of its own (frag_centre).
// static TEXELS 0 1

// TEXELS is for a character in the light of a look. All pixels of a texel of its
// skin take the share of the texel in the shadow, in a alone. The other
// channels stay 0, by which the filter leaves the pixel out.
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;

precision highp float;

in highp vec3 v_position;
in vec3 v_normal;
in highp vec3 v_viewvector;
in highp vec2 v_texture_coords;
in highp vec2 v_texture_coords_1;
in vec4 v_color;
in vec4 v_tangent;

// The depth prepass's linear depth as the second output, as the main
// pass's surface writes it (depth/view_depth), and the unpacked depth as the
// third.
layout(location = 0) out vec4 frag_color;
layout(location = 1) out vec4 frag_depth;
layout(location = 2) out vec4 frag_centre;
uniform TtPrepassInfo {
  vec4 camera_forward;  // xyz: the prepass's camera forward
  vec4 clear_way;       // the way that the camera wants to see
  vec4 clear_near;      // (bodies/clear_way.glsl)
}
prepass_info;

#include "bodies/depth_params.glsl"
#include "bodies/clear_way.glsl"

#include "bodies/pulled_table.glsl"
uniform sampler s0;
#define diffuse_map_S s0
vec4 diffuseTexel(vec2 uv) {
  return pulledTableTexel(pulledMaterials.data[vPulledMaterial.z + 0u][0], diffuse_map_S, uv);
}
uniform texture2D tt_shadow_atlas;
uniform sampler s1;
#define tt_shadow_atlas_S s1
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
uniform texture2D random_lookup;
uniform sampler s2;
#define random_lookup_S s2
uniform texture2D tt_gobo_map;
uniform sampler s3;
#define tt_gobo_map_S s3
// The apply passes' screen tiles (TtShadows._writeTiles, shadow_tiles.dart):
// per map row, 20 × 10 cells of two texels: the cell's rectangle (u0, v0,
// u1, v1; empty when the map has no quad there) and the quad's depth
// max(cell min, a).
uniform texture2D tt_shadow_tiles;
uniform sampler s4;
#define tt_shadow_tiles_S s4
// Each shadow light's maps listed per cell of a grid in its plane
// (occlusion_cells.dart). Row k holds light k. Cell c is in texel c / 2, its two
// words in xy for an even c and in zw for an odd one. Bit i is set for map i.
uniform utexture2D tt_occlusion_cells;
const int kCellSide = 32;
#if TEXELS
#include "bodies/lit_types.glsl"
#include "bodies/sunlit_textures.glsl"
#endif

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
// Max Distance, 1 for the exe's rotated taps and 0 for the smooth filter,
// the same for every light, the number of its maps). Texels 2 and 3 hold the
// rows that take a point to its column and row of the light's cells.
const int kLightRow = 81;
const int kMaxLights = 12;

// One texel of tt_shadow_info (4 × 96, nearest): texture() at its centre (the
// bundle's legacy GLSL targets have no texel fetch).
vec4 Info(int x, int y) {
  return shadow_info.rows[y * 4 + x];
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
  return texture(sampler2D(tt_shadow_atlas, tt_shadow_atlas_S), (tile.xy + (c + 0.5) / n) / tile.zw).r;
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

// Returns the lit share of the 3 × 3 texels around t for the smooth filter,
// two bilinear compares a texel apart in each direction. The weights change
// with t without steps and take no noise. Texels inside the tile come from
// four gathers of 2 × 2 texels at the corners of texels b + (1, 1), b + (3, 1),
// b + (1, 3) and b + (3, 3) (a gather's x, y, z, w are texels (0, 1), (1, 1),
// (1, 0) and (0, 0) of its 2 × 2), texels at the tile's edge from fetches
// that clamp them to the tile.
float TtSmoothLit(vec2 t, vec4 tileXY, float z) {
  float n = material_params.shadow_screen.z;
  vec2 u = clamp(t, 0.0, 1.0) * n - 1.0;
  vec2 b = floor(u);
  vec2 f = u - b;
  vec3 wx = vec3(1.0 - f.x, 1.0, f.x);
  vec3 wy = vec3(1.0 - f.y, 1.0, f.y);
  float lit = 0.0;
  if (b.x >= 0.0 && b.y >= 0.0 && b.x + 2.0 <= n - 1.0 &&
      b.y + 2.0 <= n - 1.0) {
    vec2 at = (tileXY.xy + (b + 1.0) / n) / tileXY.zw;
    vec2 stride = (2.0 / n) / tileXY.zw;
    vec4 g00 = textureGather(sampler2D(tt_shadow_atlas, tt_shadow_atlas_S), at);
    vec4 g10 = textureGather(sampler2D(tt_shadow_atlas, tt_shadow_atlas_S),
                             at + vec2(stride.x, 0.0));
    vec4 g01 = textureGather(sampler2D(tt_shadow_atlas, tt_shadow_atlas_S),
                             at + vec2(0.0, stride.y));
    vec4 g11 = textureGather(sampler2D(tt_shadow_atlas, tt_shadow_atlas_S),
                             at + stride);
    vec3 r0 = vec3(g00.w >= z ? 1.0 : 0.0, g00.z >= z ? 1.0 : 0.0,
                   g10.w >= z ? 1.0 : 0.0);
    vec3 r1 = vec3(g00.x >= z ? 1.0 : 0.0, g00.y >= z ? 1.0 : 0.0,
                   g10.x >= z ? 1.0 : 0.0);
    vec3 r2 = vec3(g01.w >= z ? 1.0 : 0.0, g01.z >= z ? 1.0 : 0.0,
                   g11.w >= z ? 1.0 : 0.0);
    lit += wy[0] * dot(wx, r0);
    lit += wy[1] * dot(wx, r1);
    lit += wy[2] * dot(wx, r2);
    return lit / 4.0;
  }
  for (int y = 0; y < 3; y++) {
    vec3 row = vec3(
        TtShadowDepth(tileXY, b + vec2(0.0, float(y))) >= z ? 1.0 : 0.0,
        TtShadowDepth(tileXY, b + vec2(1.0, float(y))) >= z ? 1.0 : 0.0,
        TtShadowDepth(tileXY, b + vec2(2.0, float(y))) >= z ? 1.0 : 0.0);
    lit += wy[y] * dot(wx, row);
  }
  return lit / 4.0;
}

// One map's occlusion; tileXY = (tile x, tile y, the atlas's columns, rows),
// intensity = its light's. The exe's filter takes 4 taps rotated by
// sRandomLookup with the kernel k_i = (−sin(iπ/2)·r, cos(iπ/2)·r)/1024,
// r = 0.375(i + 1).
float TtCasterOcc(int i, vec4 p1, float ndl, float intensity, vec4 rnd,
                  vec4 tileXY, bool exeTaps) {
  vec3 s = vec3(dot(Info(0, i), p1),
                dot(Info(1, i), p1),
                dot(Info(2, i), p1));
  // A pixel whose four taps all leave the tile on one axis (the kernel
  // reaches 1.5/1024, the smooth filter 1.5 texels) reads only the gutter,
  // which keeps the clear depth 1:
  // every tap is lit, and what the caster adds is 0 (at most a rounding
  // residue far below the 8-bit store's half step). Skipped (perf: most
  // pixels are outside most casters' maps).
  float m = 2.0 / material_params.shadow_screen.z;
  if (s.x < -m || s.x > 1.0 + m || s.y < -m || s.y > 1.0 + m) {
    return 0.0;
  }
  float z = clamp(s.z, 0.0, 1.0);
  if (!exeTaps) {
    return (1.0 - TtSmoothLit(s.xy, tileXY, z)) * ndl * intensity;
  }
  float lit = TtTapLit(s.xy + (0.375 / 1024.0) * rnd.zw, tileXY, z) +
              TtTapLit(s.xy + (-0.75 / 1024.0) * rnd.xy, tileXY, z) +
              TtTapLit(s.xy + (-1.125 / 1024.0) * rnd.zw, tileXY, z) +
              TtTapLit(s.xy + (1.5 / 1024.0) * rnd.xy, tileXY, z);
  return 0.25 * (4.0 - lit) * ndl * intensity;
}

// Whether map [i]'s apply pass reaches this pixel: one quad per marked cell
// of the 20 × 10 frustum columns over the cell's rectangle, at the depth
// max(cell min, a) under ZFUNC LESSEQUAL (formats/telltale/visual/shadows.md
// "The apply's screen tiles"). Off (every pixel) when the camera row carries
// no tangents.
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
  vec4 r = texture(sampler2D(tt_shadow_tiles, tt_shadow_tiles_S), at);
  vec4 z = texture(sampler2D(tt_shadow_tiles, tt_shadow_tiles_S), at + vec2(1.0 / 400.0, 0.0));
  return u >= r.x && u <= r.z && v >= r.y && v <= r.w && viewDepth >= z.x;
}

// The maps of light [k] that its cell at [p1] lists, bit i for map i. A
// point outside the light's grid is outside each of its maps.
uvec2 TtCellMaps(int k, vec4 p1) {
  vec2 c = vec2(dot(Info(2, kLightRow + k), p1), dot(Info(3, kLightRow + k), p1));
  float n = float(kCellSide);
  if (!(c.x >= 0.0 && c.y >= 0.0 && c.x < n && c.y < n)) {
    return uvec2(0u);
  }
  int cell = int(c.y) * kCellSide + int(c.x);
  uvec4 t = texelFetch(tt_occlusion_cells, ivec2(cell / 2, k), 0);
  return (cell & 1) == 0 ? t.xy : t.zw;
}

// Bit [bit] of [mask] (both whole numbers in floats). The half keeps the
// quotient off an integer: Metal's exp2 is not exact (exp2(1) a hair over 2
// made bit 1 of 2 read 0).
bool TtBit(float mask, float bit) {
  return mod(floor((mask + 0.5) / exp2(bit)), 2.0) > 0.5;
}

// The bytes of the packed linear depth and the view-space normal's x.
vec3 TtPackedDepthNormal(float depth, vec3 n) {
  float hi = fract(depth), lo = fract(255.0 * depth);
  vec3 right = Info(0, kCameraRow).xyz;
  return vec3(Q8(hi - lo / 255.0), Q8(lo), Q8(dot(n, right)));
}

// The smooth filter's rgb: the view-space normal's y as 0.5 + 0.5·y, 1 for a
// pixel that a pass wrote, and the normal's x as the exe stores it. The
// filter takes the depth from the centre depth's target.
vec3 TtSmoothNormal(vec3 n) {
  vec3 right = Info(0, kCameraRow).xyz;
  vec3 up = Info(3, kCameraRow).xyz;
  return vec3(Q8(0.5 + 0.5 * dot(n, up)), 1.0, Q8(dot(n, right)));
}

#if TEXELS
// The light at the place t of a map at the depth z, the blend of four compares.
// The mean over the parts of a texel is as smooth as with the wide filter of
// TtSmoothLit, whose reads are four times as many.
float TtPartLit(vec2 t, vec4 tileXY, float z) {
  float n = material_params.shadow_screen.z;
  vec2 u = clamp(t, 0.0, 1.0) * n - 0.5, b = clamp(floor(u), vec2(0.0), vec2(n - 2.0)), f = clamp(u - b, 0.0, 1.0);
  vec4 lit = step(z, textureGather(sampler2D(tt_shadow_atlas, tt_shadow_atlas_S), (tileXY.xy + (b + 1.0) / n) / tileXY.zw));
  return mix(mix(lit.w, lit.z, f.x), mix(lit.x, lit.y, f.x), f.y);
}

// The occlusion of map i on a texel of [g] with the middle [p], as the share of
// its parts in the shadow. A place outside of the map is in the light.
float TtTexelOcc(int i, LitGrid g, vec3 p, float ndl, float intensity, vec4 tileXY) {
  float occ = 0.0, m = 2.0 / material_params.shadow_screen.z;
  for (int k = 0; k < LIT_PARTS; k++) {
    vec4 q = vec4(litTexelAt(g, p, litPart(k)), 1.0);
    vec3 s = vec3(dot(Info(0, i), q), dot(Info(1, i), q), dot(Info(2, i), q));
    if (s.x < -m || s.x > 1.0 + m || s.y < -m || s.y > 1.0 + m) continue;
    occ += 1.0 - TtPartLit(s.xy, tileXY, clamp(s.z, 0.0, 1.0));
  }
  return occ / float(LIT_PARTS) * ndl * intensity;
}

// The light of a projector on the parts of a texel. [row] is that of its clip
// space and [m0], [m1] are its texture matrix. The place jumps from texel to
// texel, thus its change on the screen cannot choose the level.
float TtTexelGobo(int row, vec4 m0, vec2 m1, LitGrid g, vec3 p) {
  float light = 0.0;
  for (int k = 0; k < LIT_PARTS; k++) {
    vec4 q = vec4(litTexelAt(g, p, litPart(k)), 1.0);
    vec3 c = vec3(dot(Info(0, row), q), dot(Info(1, row), q), dot(Info(2, row), q));
    vec2 uv = vec2(dot(c.xy, m0.xz) + m1.x * c.z, dot(c.xy, m0.yw) + m1.y * c.z) / c.z;
    light += textureLod(sampler2D(tt_gobo_map, tt_gobo_map_S), uv, 0.0).r;
  }
  return light / float(LIT_PARTS);
}
#endif

void main() {
  PULL_DEPTH_PARAMS();

  vec4 d = diffuseTexel(v_texture_coords * material_params.uv_xform.xy +
                                    material_params.uv_xform.zw);
  float va = material_params.mode.w > 0.5 ? v_color.a : 1.0;
  float a = d.a * va * material_params.lm.z;
  if (material_params.mode.z > 0.5 && a <= material_params.lm.y) {
    discard;
  }
  if (material_params.mode.z > 1.5 && clearsWay(v_viewvector, prepass_info.camera_forward.xyz, prepass_info.clear_way, prepass_info.clear_near, 0.0)) {
    discard;
  }
  float view_depth = -dot(v_viewvector, prepass_info.camera_forward.xyz);
  frag_depth = vec4(view_depth, 0.0, 0.0, 1.0);
  vec4 p1 = vec4(v_position, 1.0);
  vec4 cam = Info(2, kCameraRow);
  float invFar = cam.x;
  float casters = cam.y;
  vec4 depthRow = Info(1, kCameraRow);
  float depth = dot(depthRow, p1) * invFar;
  frag_centre = vec4(depth, 0.0, 0.0, 1.0);
  frag_color = vec4(0.0);
  vec3 n = normalize(v_normal);
  float screenMask = material_params.shadow_screen.w;
  float lights = floor(screenMask / 256.0);
  bool shadowPass = false;
  bool smoothEdges = Info(1, kLightRow).z < 0.5;
#if TEXELS
  vec4 turn = material_params.uv_rot;
  vec2 uv0 = v_texture_coords;
  LitGrid grid = litGridAt(vec2(uv0.x * turn.x + uv0.y * turn.z, uv0.x * turn.y + uv0.y * turn.w) *
                            material_params.uv_xform.xy + material_params.uv_xform.zw, diffuseSize(), -v_viewvector);
  vec2 toMiddle = litToMiddle(grid), way = litWay(grid, toMiddle);
  n = normalize(n + dFdx(n) * way.x + dFdy(n) * way.y);
  // The step off the side covers the rounding of the place. A longer one would
  // miss the shadow of a sleeve on its arm.
  p1.xyz = litTexelAt(grid, v_position, toMiddle) + 0.001 * n;
#endif
  if (material_params.shadow.y > 0.5 && material_params.shadow.y < 1.5 &&
      casters > 0.5) {
    vec3 nt = TtFrame(n);
    float viewDepth = dot(depthRow, p1);
    vec4 rnd = texture(sampler2D(random_lookup, random_lookup_S), gl_FragCoord.xy * material_params.shadow_screen.xy) *
                   2.0 - 1.0;
    float occ = 0.0;
    bool tiles = cam.z > 0.0;
    if (tiles) {
      for (int i = 0; i < kMaxCasters; i++) {
        if (float(i) >= casters) {
          break;
        }
        vec4 tile = Info(3, i);
        float light = mod(floor(tile.w / 16.0), 16.0);
        // The apply passes of the lights the material receives (the
        // per-light stencil bit).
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
        // Only where one of the map's tile quads lies (a pixel no quad of
        // the light reaches keeps the buffer's clear values, as a
        // non-receiver).
        if (!TtTileCovers(i, p1, viewDepth)) {
          continue;
        }
        // The light's pass writes this pixel's rgb (ONE/ZERO).
        shadowPass = true;
        // The apply pass's N·L: the G-buffer's interpolated vertex normal.
        float ndl = clamp(dot(nt, l0.xyz) + material_params.shadow.w, 0.0, 1.0);
        // A side that is turned away takes nothing from the light's maps.
        if (ndl <= 0.0) continue;
#if TEXELS
        occ = max(occ, TtTexelOcc(i, grid, p1.xyz, ndl, l0.w, vec4(tile.xyz, mod(tile.w, 16.0))));
#else
        occ = max(occ, TtCasterOcc(i, p1, ndl, l0.w, rnd,
                                   vec4(tile.xyz, mod(tile.w, 16.0)),
                                   !smoothEdges));
#endif
      }
    } else {
      // Without screen tiles a map's apply pass reaches every receiver of
      // its light within the light's reach. The pass then runs where one
      // light that the material receives has a map. Of the light's maps the
      // pixel walks those that its cell lists, as the others add 0
      // (TtCasterOcc).
      for (int k = 0; k < kMaxLights; k++) {
        vec4 l1 = Info(1, kLightRow + k);
        if (l1.w < 0.5 || !TtBit(lights, float(k))) {
          continue;
        }
        if (l1.x > 0.5 && viewDepth > l1.y) {
          continue;
        }
        shadowPass = true;
        vec4 l0 = Info(0, kLightRow + k);
        float ndl = clamp(dot(nt, l0.xyz) + material_params.shadow.w, 0.0, 1.0);
        // A side that is turned away takes nothing from the light's maps.
        if (ndl <= 0.0) continue;
        uvec2 maps = TtCellMaps(k, p1);
        while (maps.x != 0u || maps.y != 0u) {
          int i;
          if (maps.x != 0u) {
            i = findLSB(maps.x);
            maps.x &= maps.x - 1u;
          } else {
            i = 32 + findLSB(maps.y);
            maps.y &= maps.y - 1u;
          }
          vec4 tile = Info(3, i);
#if TEXELS
          occ = max(occ, TtTexelOcc(i, grid, p1.xyz, ndl, l0.w, vec4(tile.xyz, mod(tile.w, 16.0))));
#else
          occ = max(occ, TtCasterOcc(i, p1, ndl, l0.w, rnd,
                                     vec4(tile.xyz, mod(tile.w, 16.0)),
                                     !smoothEdges));
#endif
        }
      }
    }
    if (shadowPass) {
      frag_color = vec4(smoothEdges ? TtSmoothNormal(n) : TtPackedDepthNormal(depth, n), Q8(occ));
    }
  }
  float mask = mod(screenMask, 256.0);
  if (mask > 0.5) {
    // SceneGBuffer's normal (effect 9): the view-space vertex normal,
    // spheremap-encoded, xy = n.xy / sqrt(8·n.z + 8) + 0.5.
    vec3 nv = vec3(dot(n, Info(0, kCameraRow).xyz), dot(n, Info(3, kCameraRow).xyz),
                   -dot(n, depthRow.xyz));
    vec2 enc = nv.xy / sqrt(8.0 * nv.z + 8.0) + 0.5;
    vec2 encQ = vec2(Q8(enc.x), Q8(enc.y));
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
      vec2 rg = vec2(0.0);
      if (inside) {
        vec4 m0 = Info(0, row + 1);
        vec2 m1 = Info(1, row + 1).xy;
        vec2 uv = vec2(cx * m0.x + cy * m0.z + m1.x * cw,
                       cx * m0.y + cy * m0.w + m1.y * cw) / cw;
#if TEXELS
        g = Q8(TtTexelGobo(row, m0, m1, grid, p1.xyz) * st.x);
#else
        g = Q8(texture(sampler2D(tt_gobo_map, tt_gobo_map_S), uv).r * st.x);
#endif
        rg = encQ;
      }
      // RGB is written ONE/ZERO by every apply pass: the last pass at the
      // pixel wins (a projector before the shadow light in the light list
      // is overwritten by the shadow light's passes); alpha is MAX.
      // The smooth filter keeps the normal at every receiver for
      // FX_OcclusionFilter's tap weights, which a projector's rgb would set
      // to 0.
      if (smoothEdges) {
        if (!shadowPass) frag_color.rgb = TtSmoothNormal(n);
      } else if (!(shadowPass && st.z < 0.5)) {
        frag_color.rg = rg;
        frag_color.b = g;
      }
      frag_color.a = max(frag_color.a, g);
    }
  }
#if TEXELS
  frag_color.rgb = vec3(0.0);
  frag_centre = vec4(0.0);
#endif
}

