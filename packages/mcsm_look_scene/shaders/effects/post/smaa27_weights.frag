#version 460 core
// vertex post/screen_ndc.vert

// S1 FX_SMAA_BlendWeight (effect 27, vs 5545 / ps 5546; post entry 16,
// RT38 SMAA_Edges → RT39 SMAA_Blend, cleared): SMAA 2.7's blending weight
// calculation at the HIGH preset (16 search steps, 8 diagonal steps, corner
// rounding 25), SMAA 1x (no subsample offsets). Transcribed from the shader
// pack's bytecode, branch for branch (formats/telltale/visual/post.md
// "Anti-aliasing"): the 2.7 searches (255-step loops bounded by the vertex
// stage's end points, SMAASearchLength(bias, 0.5) on the 66 × 33 search
// lookup), the 2.7 diagonals and corners, and the area lookup's r/a (the
// exe's smaa_area_lookup is DXT5; HLSL_3 selects .ra).
//
// Samplers: edges and area bilinear, search point (the d3dtx's own state).

precision highp float;

uniform SmaaInfo {
  vec4 metrics;
}
smaa_info;

uniform texture2D edges_texture;
uniform sampler s0;
#define edges_texture_S s0
uniform texture2D area_texture;
uniform sampler s1;
#define area_texture_S s1
uniform texture2D search_texture;
uniform sampler s2;
#define search_texture_S s2

in vec2 v_uv;
out vec4 frag_color;

vec4 edgesAt(vec2 at) { return textureLod(sampler2D(edges_texture, edges_texture_S), at, 0.0); }

// SMAA_AREATEX_PIXEL_SIZE and its half (c9), the diagonal half's offset
// (c10).
const vec2 kAreaPixel = vec2(0.0062500000931322575, 0.0017857142956927419);
const vec2 kAreaHalf = vec2(0.0031250000465661287, 0.0008928571478463709);
const vec2 kAreaDiagOffset = vec2(0.503125011920929, 0.0008928571478463709);
const float kSearchLimit = 0.8281000256538391;

// SMAASearchDiag1 (both lanes' e) along [dir], counted from texcoord + dir.
float searchDiag1(vec2 dir, float c) {
  vec2 px = smaa_info.metrics.xy;
  vec2 at = px * dir + v_uv;
  float i = 0.0;
  float eg = 0.0;
  for (int k = 0; k < 8; k++) {
    vec4 e = edgesAt(at);
    eg = e.y;
    if (e.x + e.y < 1.899999976158142) break;
    at += px * dir;
    i += 1.0;
  }
  return i + (eg > 0.8999999761581421 ? c : 0.0);
}

// SMAASearchDiag2: e.g here, e.r one pixel to the right.
float searchDiag2(vec2 dir, float c) {
  vec2 px = smaa_info.metrics.xy;
  vec2 at = px * dir + v_uv;
  float i = 0.0;
  float eg = 0.0;
  for (int k = 0; k < 8; k++) {
    float g = edgesAt(at).y;
    float r = edgesAt(px * vec2(1.0, 0.0) + at).x;
    eg = g;
    if (r + g < 1.899999976158142) break;
    at += px * dir;
    i += 1.0;
  }
  return i + (eg > 0.8999999761581421 ? c : 0.0);
}

vec2 areaDiag(vec2 d, vec2 e) {
  vec2 ee = vec2(7.0 - d.x >= 0.0 ? e.x * 20.0 : 0.0,
                 7.0 - d.y >= 0.0 ? e.y * 20.0 : 0.0);
  vec4 a = textureLod(sampler2D(area_texture, area_texture_S), (d + ee) * kAreaPixel + kAreaDiagOffset,
                      0.0);
  return a.xw;
}

// SMAACalculateDiagWeights.
vec2 diagWeights(vec2 e) {
  vec2 px = smaa_info.metrics.xy;
  vec2 w = vec2(0.0);
  vec2 d;
  d.x = searchDiag1(vec2(-1.0, 1.0), 1.0);
  d.x = -e.x >= 0.0 ? 0.0 : d.x;
  d.y = searchDiag1(vec2(1.0, -1.0), 0.0);
  if (2.0 < d.x + d.y) {
    vec4 at = px.xyxy * vec4(-d.x, d.x, d.y, -d.y) + v_uv.xyxy;
    float cx = edgesAt(px * vec2(-1.0, 0.0) + at.xy).y;
    float cy = edgesAt(at.xy).x;
    float cz = edgesAt(px * vec2(1.0, 0.0) + at.zw).y;
    float cw = edgesAt(px * vec2(1.0, -1.0) + at.zw).x;
    w = areaDiag(d, vec2(cx, cz) * 2.0 + vec2(cy, cw));
  }
  d.x = searchDiag2(vec2(-1.0, -1.0), 0.0);
  float right = edgesAt(px * vec2(1.0, 0.0) + v_uv).x;
  float dy = searchDiag2(vec2(1.0, 1.0), 1.0);
  d.y = -right >= 0.0 ? 0.0 : dy;
  if (2.0 < d.x + d.y) {
    vec4 at = px.xyxy * vec4(-d.x, -d.x, d.y, d.y) + v_uv.xyxy;
    float cx = edgesAt(px * vec2(-1.0, 0.0) + at.xy).y;
    float cy = edgesAt(px * vec2(0.0, -1.0) + at.xy).x;
    vec4 czw = edgesAt(px * vec2(1.0, 0.0) + at.zw);
    // The second diagonal's area comes back swapped (2.7's `.gr`; ps 5546
    // `add r0.yz, r0, r2.xwxw`).
    w += areaDiag(d, vec2(cx, czw.y) * 2.0 + vec2(cy, czw.x)).yx;
  }
  return w;
}

// sqrt(|d|) as ps 5546 computes it: rcp(rsq(|d|)).
vec2 rootOf(vec2 d) { return 1.0 / inversesqrt(abs(d)); }

// SMAAArea: dist is sqrt(|d|).
vec2 area(vec2 dist, vec2 e) {
  vec2 r = e * 4.0 + 0.5;
  r = r - fract(r);
  vec4 a = textureLod(sampler2D(area_texture, area_texture_S), (r * 16.0 + dist) * kAreaPixel + kAreaHalf,
                      0.0);
  return a.xw;
}

float searchLength(vec2 e, float bias) {
  return textureLod(sampler2D(search_texture, search_texture_S), vec2(e.x * 0.5 + bias, e.y), 0.0).x;
}

void main() {
  vec2 px = smaa_info.metrics.xy;
  vec2 pix = v_uv * (1.0 / px);
  vec4 off0 = px.xyxy * vec4(-0.25, -0.125, 1.25, -0.125) + v_uv.xyxy;
  vec4 off1 = px.xyxy * vec4(-0.125, -0.25, -0.125, 1.25) + v_uv.xyxy;
  vec4 off2 = px.xxyy * vec4(-32.0, 32.0, -32.0, 32.0) +
              vec4(off0.x, off0.z, off1.y, off1.w);

  vec4 out_w = vec4(0.0);
  vec4 e = edgesAt(v_uv);
  float west = e.x;
  if (-e.y < 0.0) {
    // Edge at north. Diagonals first; a diagonal skips the rest.
    vec2 dw = diagWeights(e.xy);
    if (dw.x + dw.y == 0.0) {
      // SMAASearchXLeft.
      vec2 at = off0.xy;
      vec2 s = vec2(0.0, 1.0);
      for (int k = 0; k < 255; k++) {
        if (!(at.x > off2.x && s.y > kSearchLimit && s.x == 0.0)) break;
        s = edgesAt(at).xy;
        at.x -= px.x * 2.0;
      }
      float left = px.x * 3.25 + at.x;
      left = (searchLength(s, 0.0) * px.x) * -255.0 + left;
      float e1 = edgesAt(vec2(left, off1.y)).x;
      // SMAASearchXRight.
      at = off0.zw;
      s = vec2(0.0, 1.0);
      for (int k = 0; k < 255; k++) {
        if (!(at.x < off2.y && s.y > kSearchLimit && s.x == 0.0)) break;
        s = edgesAt(at).xy;
        at.x += px.x * 2.0;
      }
      float right = px.x * -0.25 + at.x;
      right = px.x * -3.0 + right;
      right = (searchLength(s, 0.5) * px.x) * 255.0 + right;
      vec2 d = vec2(left, right) * (1.0 / px.x) - pix.x;
      vec2 sq = rootOf(d);
      float e2 = edgesAt(vec2(right + px.x, off1.y)).x;
      vec2 a = area(sq, vec2(e1, e2));
      // SMAADetectHorizontalCornerPattern (2.7).
      vec4 c = vec4(d.x * px.x + v_uv.x, v_uv.y, d.y * px.x + v_uv.x, v_uv.y);
      vec2 l = vec2(edgesAt(vec2(c.x, c.y + px.y)).x,
                    edgesAt(vec2(c.x, c.y - 2.0 * px.y)).x);
      vec2 r = vec2(edgesAt(vec2(c.z + px.x, c.w + px.y)).x,
                    edgesAt(vec2(c.z + px.x, c.w - 2.0 * px.y)).x);
      vec2 wl = clamp(1.25 - l, 0.0, 1.0) * a;
      vec2 wr = clamp(1.25 - r, 0.0, 1.0) * a;
      out_w.xy = abs(d.x) - abs(d.y) >= 0.0 ? wr : wl;
    } else {
      out_w.xy = dw;
      west = 0.0;
    }
  }
  if (-west < 0.0) {
    // Edge at west: SMAASearchYUp.
    vec2 at = off1.xy;
    vec2 s = vec2(1.0, 0.0);
    for (int k = 0; k < 255; k++) {
      if (!(at.y > off2.z && s.x > kSearchLimit && s.y == 0.0)) break;
      s = edgesAt(at).xy;
      at.y -= px.y * 2.0;
    }
    float top = px.y * 3.25 + at.y;
    top = (searchLength(s.yx, 0.0) * px.y) * -255.0 + top;
    float e1 = edgesAt(vec2(off0.x, top)).y;
    // SMAASearchYDown.
    at = off1.zw;
    s = vec2(1.0, 0.0);
    for (int k = 0; k < 255; k++) {
      if (!(at.y < off2.w && s.x > kSearchLimit && s.y == 0.0)) break;
      s = edgesAt(at).xy;
      at.y += px.y * 2.0;
    }
    float bottom = px.y * -0.25 + at.y;
    bottom = px.y * -3.0 + bottom;
    bottom = (searchLength(s.yx, 0.5) * px.y) * 255.0 + bottom;
    vec2 d = vec2(top, bottom) * (1.0 / px.y) - pix.y;
    vec2 sq = rootOf(d);
    float e2 = edgesAt(vec2(off0.x, bottom + px.y)).y;
    vec2 a = area(sq, vec2(e1, e2));
    // SMAADetectVerticalCornerPattern (2.7).
    vec4 c = vec4(v_uv.x, d.x * px.y + v_uv.y, v_uv.x, d.y * px.y + v_uv.y);
    vec2 t = vec2(edgesAt(vec2(c.x + px.x, c.y)).y,
                  edgesAt(vec2(c.x - 2.0 * px.x, c.y)).y);
    vec2 b = vec2(edgesAt(vec2(c.z + px.x, c.w + px.y)).y,
                  edgesAt(vec2(c.z - 2.0 * px.x, c.w + px.y)).y);
    vec2 wt = clamp(1.25 - t, 0.0, 1.0) * a;
    vec2 wb = clamp(1.25 - b, 0.0, 1.0) * a;
    out_w.zw = abs(d.x) - abs(d.y) >= 0.0 ? wb : wt;
  }
  frag_color = out_w;
}
