#version 460 core

// S1's FX_OcclusionFilter (formats/telltale/visual/shadows.md
// "FX_OcclusionFilter"), one direction: ps 5556 (horizontal) or ps 5557
// (vertical, reading the first pass's output). VAR_SHARP_SHADOWS is off.
//   step = min(1 pixel, sCameraFilterSize / centreDepth),
//          sCameraFilterSize = 1/(800·sCameraParams·far): 1/800 world unit;
//   taps at ±3 and ±6 steps (LINEAR, CLAMP), weight
//          wᵢ = max(1 − 2|n.x − nᵢ.x| − 8000|d − dᵢ|, 0),
//          d = the centre's linear depth (sLinearDepthMap), dᵢ = the tap's
//          packed rg;
//   out.rgb = the centre's, out.a = (a + Σ wᵢ·aᵢ)/(1 + Σ wᵢ) (UNORM8).
// The input is tt_shadow_occlusion.frag's target: r = the unpacked linear
// depth, g = the packed one, b = n.x, a = the occlusion.

precision highp float;

uniform sampler2D occlusion_in;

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

// One texel: texture() at its centre (the bundle's legacy GLSL targets have
// no texel fetch); the LINEAR sampler returns the texel itself there.
vec4 Texel(vec2 p) {
  return texture(occlusion_in, (p + 0.5) * info.size.zw);
}

// A LINEAR read at pixel position p (texel centres at whole numbers), CLAMP:
// the hardware's bilinear tap, as the exe's sampler takes it (one fetch, not
// four; at whole-pixel steps, most pixels, it is the texel itself).
vec4 Bilinear(vec2 p) {
  return texture(occlusion_in, (p + 0.5) * info.size.zw);
}

float Q8(float x) { return floor(clamp(x, 0.0, 1.0) * 255.0 + 0.5) / 255.0; }

void main() {
  vec2 here = floor(gl_FragCoord.xy);
  vec4 c = Texel(here);
  float stride = c.r > 0.0 ? min(1.0, info.axis.z / c.r) : 1.0;
  float sum = c.a;
  float weights = 0.0;
  for (int k = 0; k < 4; k++) {
    float o = (k == 0 ? -6.0 : k == 1 ? -3.0 : k == 2 ? 3.0 : 6.0) * stride;
    vec4 t = Bilinear(here + info.axis.xy * o);
    float w = max(1.0 - 2.0 * abs(c.b - t.b) - 8000.0 * abs(c.r - t.g), 0.0);
    sum += w * t.a;
    weights += w;
  }
  frag_color = vec4(c.rgb, Q8(sum / (1.0 + weights)));
}
