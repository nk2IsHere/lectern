#version 460 core
// World sprites in both seasons: a text's quads (glyphs, their shadows,
// its background box) and S1's particles. The vertex through the world
// rows, then the camera's view-projection rows, in the order
// Minecraft2.exe's SceneSimple does it (formats/s2/shaders.md), so S2's
// texts keep their bits; the colour the vertex's times the sprite's, the
// texture coordinate through the sprite's texture matrix.
precision highp float;

// The view-projection rows for row vectors, as the exe's BufferCamera
// begins (S2 binds its camera's bytes, S1 its own).
uniform FrameCamera {
  vec4 viewProjection[4];
}
cb0;

// The world rows, as the exe's BufferObject begins.
uniform FrameObject {
  vec4 world[3];
}
cb1;

uniform FrameSprite {
  // The text's colour (its alpha the Text Alpha Multiply).
  vec4 color;
  // The texture matrix: u' = v·m0.z + u·m0.x + m1.x, v' = v·m0.w + u·m0.y + m1.y.
  vec4 uvMatrix0;
  vec4 uvMatrix1;
  // x the colour scale (S1's exposure, 1 for S2), y 1 for a shadow (the
  // vertex colour with the texture's alpha), z 1 for premultiplied output
  // (GameApp.exe's layers) and 2 for one of them that writes its depth, w 1 for alpha written as 0 (GameApp.exe's
  // additive particles).
  vec4 params;
}
cb2;

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;
layout(location = 2) in vec4 vsi2_COLOR0;

layout(location = 0) out vec4 color;
layout(location = 1) out vec2 uv;

invariant gl_Position;

void main() {
  vec4 p = vsi0_POSITION0;
  vec4 w0 = cb1.world[0], w1 = cb1.world[1], w2 = cb1.world[2];
  float t0 = (fma(float(p.z), float(w2.z), float(fma(float(p.y), float(w2.y), float((p.x * w2.x))))) + w2.w);
  float t1 = (fma(float(p.z), float(w0.z), float(fma(float(p.y), float(w0.y), float((p.x * w0.x))))) + w0.w);
  float t2 = (fma(float(p.z), float(w1.z), float(fma(float(p.y), float(w1.y), float((p.x * w1.x))))) + w1.w);
  color = vsi2_COLOR0.xyzw * cb2.color;
  vec2 t = vsi1_TEXCOORD0;
  uv = vec2((((t.y * cb2.uvMatrix0.z) + (t.x * cb2.uvMatrix0.x)) + cb2.uvMatrix1.x),
            (((t.y * cb2.uvMatrix0.w) + (t.x * cb2.uvMatrix0.y)) + cb2.uvMatrix1.y));
  gl_Position = (fma(vec4(t0), vec4(cb0.viewProjection[2]),
                     vec4(fma(vec4(t1), vec4(cb0.viewProjection[0]),
                              vec4((t2 * cb0.viewProjection[1]))))) +
                 cb0.viewProjection[3]);
}
