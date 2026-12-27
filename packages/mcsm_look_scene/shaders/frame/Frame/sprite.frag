#version 460 core
// A sprite's pixel: the texel times the colour, or for a text's shadow
// the colour with the texel's alpha, as Minecraft2.exe's
// SceneSimple_Texture and _AlphaOnly compute it; scaled by params.x (1
// there); premultiplied for GameApp.exe's layers, its colour kept at or
// above zero and its alpha in 0–1 as S1's text and particle programs keep
// them; alpha written as 0 for S1's additive particles, which then add
// under the premultiplied "over" blend. A text that writes its depth has 2 in
// params.z and leaves out what is nearly clear.
precision highp float;

uniform FrameSprite {
  vec4 color;
  vec4 uvMatrix0;
  vec4 uvMatrix1;
  vec4 params;
}
cb2;

uniform texture2D image; // t0
uniform sampler s0;
#define image_S s0

layout(location = 0) in vec4 color;
layout(location = 1) in vec2 uv;
layout(location = 0) out vec4 frag_color;

void main() {
  vec4 t = texture(sampler2D(image, image_S), vec2(uv.x, uv.y));
  float e = cb2.params.x;
  vec4 c = cb2.params.y > 0.5
               ? (vec4(color.x, color.y, color.z, t.w) * vec4(e, e, e, color.w))
               : (vec4((t.x * color.x), (t.y * color.y), (t.z * color.z), t.w) *
                  vec4(e, e, e, color.w));
  if (cb2.params.z > 0.5) {
    c = vec4(max(c.rgb, vec3(0.0)), clamp(c.a, 0.0, 1.0));
    c.rgb *= c.a;
  }
  if (cb2.params.z > 1.5 && c.a < 0.3) discard;
  if (cb2.params.w > 0.5) c.a = 0.0;
  frag_color = c;
}
