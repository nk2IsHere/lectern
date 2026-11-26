#version 460 core
// The new depth of field's full-size input in both seasons (each exe's
// FX_NewDepthOfFieldPrepare; formats/telltale/visual/post.md "Depth of
// field"), of our own design over quad.vert's whole-target rectangle: the
// colour, and in alpha the circle of confusion of the pixel's view depth
// against the near and far sharp and blurry planes, around a half. The
// depth is decoded as z = −(d·scale + offset) (GameApp.exe's planar view
// depth as it is; Minecraft2.exe's linear depth over its clip range), and
// with the merge Minecraft2.exe's nearer transparent layer covers it.
// GameApp.exe's colour is display-encoded and clamped; Minecraft2.exe's is
// scaled by the camera's exposure.
precision highp float;

uniform FrameDofPrepare {
  // The near blurry, near sharp, far sharp and far blurry planes (view z,
  // negative in front).
  vec4 planes;
  // x the near scale, y the far scale.
  vec4 scales;
  // x the depth's scale, y its offset, z the transparent layer's merge (its
  // forced-depth offset; 0: no merge), w 1 for the merge's form.
  vec4 depth;
  // x the colour's scale, y 1 to clamp it to 0..1.
  vec4 colour;
}
cb1;

uniform texture2D source; // t0
uniform sampler s0;
#define source_S s0
uniform texture2D linearDepth;
uniform sampler s1;
#define linearDepth_S s1
// Minecraft2.exe's transparent layer's depth (x, y) and cover (w); the
// linear depth where there is none.
uniform texture2D layerDepth;
uniform sampler s2;
#define layerDepth_S s2
#define SAMPLE(name, at) texture(sampler2D(name, name##_S), at)

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 frag_color;

void main() {
  float d = SAMPLE(linearDepth, uv).x;
  bool merge = cb1.depth.w > 0.5;
  if (merge) {
    vec3 layer = SAMPLE(layerDepth, uv).xyw;
    float at = layer.y * 0.003921569 + layer.x;
    float solid = layer.z < 0.1 ? 0.0 : 1.0;
    float present = (at > 0.0 ? 1.0 : 0.0) * cb1.depth.z;
    float cover = clamp(layer.z * solid + present, 0.0, 1.0);
    d = d >= at ? cover * (at - d) + d : d;
  }
  float z = merge ? -(d * cb1.depth.x + cb1.depth.y)
                  : -fma(d, cb1.depth.x, cb1.depth.y);
  vec4 p = cb1.planes;
  float far = p.z < z ? 0.0 : (max(z, p.w) - p.z) * cb1.scales.y;
  float near = (min(z, p.x) - p.y) * cb1.scales.x;
  float confusion = p.y < z ? near : far;
  vec3 c = SAMPLE(source, uv).rgb * cb1.colour.x;
  if (cb1.colour.y > 0.5) c = clamp(c, 0.0, 1.0);
  frag_color = vec4(c, merge ? confusion * 0.5 + 0.5 : fma(confusion, 0.5, 0.5));
}
