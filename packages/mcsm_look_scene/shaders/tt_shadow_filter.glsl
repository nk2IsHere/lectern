// The body of tt_shadow_filter8.frag: FX_OcclusionFilter (tt_shadow_filter.frag
// has the maths and the exe references) over the occlusion buffer in the
// exe's layout (tt_shadow_occlusion8*.frag): r, g = the packed linear depth's
// two bytes, b = n.x, a = the occlusion, as bytes' values (RGBA8 on the mcsm6
// engine, RGBA32F on Flutter's, which builds a pass's targets with the first
// one's format), and the centre depth (sLinearDepthMap) in its own target.
// Both read the same bytes and give the same frame: every texel is rebuilt
// from its bytes here, and the bilinear taps are done here too (the sampler
// filters UNORM8 and float texels with different arithmetic).

precision highp float;

uniform sampler2D occlusion_in;
uniform sampler2D centre_depth;

uniform OcclusionFilterInfo {
  // xy: the pass's axis in pixels ((1, 0) or (0, 1)); z: the axis's scale
  // size·P/(1600·far) (P = P00 or P11): step = min(1, z / centre depth).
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
  return texture(occlusion_in, (p + 0.5) * info.size.zw);
}

float Q8(float x) { return floor(clamp(x, 0.0, 1.0) * 255.0 + 0.5) / 255.0; }

#include <shaders/tt_shadow_pack.glsl>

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
  float d = texture(centre_depth, (here + 0.5) * info.size.zw).r;
  float stride = d > 0.0 ? min(1.0, info.axis.z / d) : 1.0;
  float sum = cf.a;
  float weights = 0.0;
  for (int k = 0; k < 4; k++) {
    float o = (k == 0 ? -6.0 : k == 1 ? -3.0 : k == 2 ? 3.0 : 6.0) * stride;
    vec4 t = Bilinear(here + info.axis.xy * o);
    float w = max(1.0 - 2.0 * abs(cf.b - t.b) - 8000.0 * abs(d - t.g), 0.0);
    sum += w * t.a;
    weights += w;
  }
  // rgb: the centre's bytes (the vertical pass reads them back).
  frag_color = vec4(Q8(c.r), Q8(c.g), Q8(c.b), Q8(sum / (1.0 + weights)));
}
