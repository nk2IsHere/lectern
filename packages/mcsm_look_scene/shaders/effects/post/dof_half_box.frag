#version 460 core
// vertex post/screen_ndc.vert

// S1 FX_NewDepthOfFieldPrepareHalf (effect 56, ps 5641; post pass 41): one
// bilinear tap at the half-size target's texel centre, a 2×2 box of the
// prepared image (colour and coc alike).

precision highp float;

uniform texture2D source_image;
uniform sampler s0;
#define source_image_S s0

in vec2 v_uv;
out vec4 frag_color;

void main() {
  frag_color = texture(sampler2D(source_image, source_image_S), v_uv);
}
