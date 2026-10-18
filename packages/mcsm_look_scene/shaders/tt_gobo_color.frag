#version 460 core

// S1's type-6 projector ("Gobo Color": effect 50 ProjectedTextureColor, vs 5608 /
// ps 5633), drawn into the colour buffer after Main_Alpha and before Glow
// (docs/formats/visual.md "Projector lights"). The pixel's position comes from
// the scene's linear depth; the light's clip x, y, w (mcsm_look goboClipRows) and
// the 3×2 texture matrix (goboTextureMatrix) place the projected texture:
// inside iff x − w, y − w, −x − w, −y − w are all ≥ 0, uv = ((x, y)/w, 1)·T;
// oC0 = inside ? gobo × colour : gutter. The exe blends it by Light Spot Alpha
// Mode (0x4f67a0); this pass reads the display image and blends by hand.
// Only the light's receivers take it (the stencil, here `receiver_mask`).

precision highp float;

uniform sampler2D input_color;
uniform sampler2D input_depth;
uniform sampler2D gobo_map;
uniform sampler2D receiver_mask;

uniform PostCameraInfo {
  vec4 projection;
  vec4 camera_right;
  vec4 camera_up;
  vec4 camera_forward;
  vec4 camera_position;
}
cam;

uniform GoboColorInfo {
  // The light's clip rows: x, y, w of a flutter_scene world point.
  vec4 row_x;
  vec4 row_y;
  vec4 row_w;
  // sShadowTextureMatrix0 (m00, m01, m10, m11) and 1 (m30, m31).
  vec4 tex0;
  vec4 tex1;
  // sShadowLightColor: rgb = (dark + (colour − dark)·dimmer)·intensity,
  // a = Light Spot Alpha.
  vec4 color;
  // x: the gutter (1 for the multiply modes, else 0), y: the blend (0 none,
  // 1 alpha, 2 add, 3 multiply, 4 ZERO/INVSRCCOLOR).
  vec4 params;
}
gobo;

in vec2 v_uv;
out vec4 frag_color;

// flutter_scene's view_projection.glsl: the view-space point under screen
// UV [uv] (V down) at planar depth [z] (eye at the origin looking down +Z).
vec3 ViewPositionFromUv(vec2 uv, float z, vec2 scale, vec3 offset) {
  vec2 ndc = vec2(2.0 * uv.x - 1.0, 1.0 - 2.0 * uv.y);
  return vec3((ndc - offset.xy) * scale * mix(z, 1.0, offset.z), z);
}

void main() {
  vec4 dst = texture(input_color, v_uv);
  if (texture(receiver_mask, v_uv).a < 0.5) {
    frag_color = dst;
    return;
  }
  vec3 view = ViewPositionFromUv(
      v_uv, texture(input_depth, v_uv).r, cam.projection.xy,
      vec3(cam.camera_right.w, cam.camera_up.w, cam.camera_forward.w));
  vec4 p = vec4(cam.camera_position.xyz + cam.camera_right.xyz * view.x +
                    cam.camera_up.xyz * view.y + cam.camera_forward.xyz * view.z,
                1.0);
  float cx = dot(gobo.row_x, p);
  float cy = dot(gobo.row_y, p);
  float cw = dot(gobo.row_w, p);
  bool inside = cx - cw >= 0.0 && cy - cw >= 0.0 && -cx - cw >= 0.0 && -cy - cw >= 0.0;
  vec4 src = vec4(gobo.params.x);
  if (inside) {
    vec2 uv = vec2(cx * gobo.tex0.x + cy * gobo.tex0.z + gobo.tex1.x * cw,
                   cx * gobo.tex0.y + cy * gobo.tex0.w + gobo.tex1.y * cw) / cw;
    src = texture(gobo_map, uv) * gobo.color;
  }
  src = clamp(src, 0.0, 1.0);
  int mode = int(gobo.params.y + 0.5);
  vec3 c;
  if (mode == 1) {
    c = src.rgb * src.a + dst.rgb * (1.0 - src.a);  // SRCALPHA/INVSRCALPHA
  } else if (mode == 2) {
    c = src.rgb * src.a + dst.rgb;  // SRCALPHA/ONE
  } else if (mode == 3) {
    c = dst.rgb * src.rgb;  // DESTCOLOR/ZERO
  } else if (mode == 4) {
    c = dst.rgb * (1.0 - src.rgb);  // ZERO/INVSRCCOLOR
  } else {
    c = src.rgb;  // no blend: the colour overwrites
  }
  // The exe's RGBA8 target saturates; RGB only when blending (0x682dd3).
  frag_color = vec4(clamp(c, 0.0, 1.0), mode == 0 ? src.a : dst.a);
}
