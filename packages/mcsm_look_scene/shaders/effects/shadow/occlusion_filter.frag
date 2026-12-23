#version 460 core
// vertex post/screen_ndc.vert

// S1's FX_OcclusionFilter over the occlusion buffer in the exe's layout
// (shadow/occlusion), r and g the packed linear depth's two bytes, b n.x and a
// the occlusion, as bytes' values, and the centre depth (sLinearDepthMap) in
// its own target. The stage rebuilds every texel from its bytes and makes the
// bilinear taps itself, as a sampler filters UNORM8 and float texels with
// different arithmetic.

precision highp float;

uniform texture2D occlusion_in;
uniform sampler s0;
#define occlusion_in_S s0
uniform texture2D centre_depth;
uniform sampler s1;
#define centre_depth_S s1

uniform OcclusionFilterInfo {
  // xy: the pass's axis in pixels ((1, 0) or (0, 1)); z: the axis's scale
  // size·P/(1600·far) (P = P00 or P11): step = min(1, z / centre depth);
  // w: 0 for the exe's taps, else the smooth filter's reach along an edge
  // over the exe's.
  vec4 axis;
  // xy: the target's size in pixels, zw: 1/size
  vec4 size;
}
info;

in vec2 v_uv;
out vec4 frag_color;

// One texel: texture() at its centre with a NEAREST sampler (the bundle's
// legacy GLSL targets have no texel fetch).
vec4 Texel(vec2 p) {
  return texture(sampler2D(occlusion_in, occlusion_in_S), (p + 0.5) * info.size.zw);
}

// The centre depth (the linear depth as a float) at pixel p.
float CentreDepth(vec2 p) {
  return texture(sampler2D(centre_depth, centre_depth_S), (p + 0.5) * info.size.zw).r;
}

float Q8(float x) { return floor(clamp(x, 0.0, 1.0) * 255.0 + 0.5) / 255.0; }

#include "bodies/occlusion_pack.glsl"

// A texel as the taps read it (r unused): g = the packed linear depth
// (x + y/255), b = n.x, a = the occlusion, rebuilt from the stored bytes.
vec4 FloatTexel(vec2 p) {
  vec4 t = Texel(p);
  return vec4(0.0, TtPackDepth(K8(t.r), K8(t.g)), Q8(t.b), Q8(t.a));
}

// A LINEAR read at pixel position p (texel centres at whole numbers), CLAMP:
// the hardware's bilinear tap, as the exe's sampler takes it, done here: the
// two texels it spans along the pass's axis (the other coordinate is a texel
// centre) lerped in float with an 8-bit weight (D3D's filtering precision).
vec4 Bilinear(vec2 p) {
  vec2 ax = info.axis.xy;
  float n = dot(info.size.xy, ax);
  float t = dot(p, ax);
  float lo = floor(t);
  float w = floor((t - lo) * 256.0 + 0.5) / 256.0;
  vec2 other = p * (1.0 - ax);
  vec4 a = FloatTexel(other + ax * clamp(lo, 0.0, n - 1.0));
  if (w == 0.0) return a;
  vec4 b = FloatTexel(other + ax * clamp(lo + 1.0, 0.0, n - 1.0));
  return mix(a, b, w);
}

void main() {
  vec2 here = floor(gl_FragCoord.xy);
  vec4 c = Texel(here);
  vec4 cf = FloatTexel(here);
  float d = texture(sampler2D(centre_depth, centre_depth_S), (here + 0.5) * info.size.zw).r;
  // A pixel without a receiver holds zeros and no tap of the smooth filter
  // counts for it.
  if (d == 0.0 && c.g == 0.0 && info.axis.w > 0.0) {
    frag_color = vec4(0.0);
    return;
  }
  float stride = d > 0.0 ? min(1.0, info.axis.z / d) : 1.0;
  float sum = cf.a;
  float weights = 0.0;
  if (info.axis.w > 0.0) {
    // The smooth filter takes 8 taps 1.5 steps apart, each the nearest
    // texel. The reach is the exe's 6 steps across an edge and up to axis.w
    // times that along it, which evens out the steps of the map's texels
    // and keeps the edge's width. The edge's direction comes from the
    // differences 6 · axis.w pixels apart, about the length of a step of the
    // map at large sizes.
    vec2 ax = info.axis.xy;
    vec2 across = ax.yx;
    float g = 6.0 * info.axis.w;
    float gAlong = Texel(here + ax * g).a - Texel(here - ax * g).a;
    float gAcross = Texel(here + across * g).a - Texel(here - across * g).a;
    float along = gAcross * gAcross / (gAlong * gAlong + gAcross * gAcross + 1e-4);
    float spacing = 1.5 * stride * (1.0 + (info.axis.w - 1.0) * along);
    // A tap counts while its depth lies within 0.5 % of the centre's plane
    // along the axis, the slope taken on the side without a step, and its
    // normal's x and y are close to the centre's (rgb of the occlusion pass's
    // smooth form). Pixels outside the buffer's passes do not count.
    float dl = d - CentreDepth(here - ax), dr = CentreDepth(here + ax) - d;
    float slope = abs(dl) < abs(dr) ? dl : dr;
    float tolerance = 0.005 * d + 1e-9;
    for (int k = 1; k <= 4; k++) {
      for (int side = -1; side <= 1; side += 2) {
        float o = floor(float(side * k) * spacing + 0.5);
        vec2 p = here + ax * o;
        vec4 t = Texel(p);
        float off = abs(CentreDepth(p) - (d + o * slope)) / tolerance;
        float turn = 2.0 * abs(c.b - t.b) + 4.0 * abs(c.r - t.r);
        float w = t.g > 0.5 ? max(1.0 - turn - off, 0.0) : 0.0;
        sum += w * t.a;
        weights += w;
      }
    }
  } else {
    for (int k = 0; k < 4; k++) {
      float o = (k == 0 ? -6.0 : k == 1 ? -3.0 : k == 2 ? 3.0 : 6.0) * stride;
      vec4 t = Bilinear(here + info.axis.xy * o);
      float w = max(1.0 - 2.0 * abs(cf.b - t.b) - 8000.0 * abs(d - t.g), 0.0);
      sum += w * t.a;
      weights += w;
    }
  }
  // rgb: the centre's bytes (the vertical pass reads them back).
  frag_color = vec4(Q8(c.r), Q8(c.g), Q8(c.b), Q8(sum / (1.0 + weights)));
}
