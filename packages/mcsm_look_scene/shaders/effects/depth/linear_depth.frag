#version 460 core
// vertex depth/linear_depth.vert
// The pixel stage of SceneForceLinearDepth of Minecraft2.exe for a material
// whose linear depth programs read the alpha of one texture and no value of
// the material. The target takes the view depth over the far plane in two
// bytes, 1 and the texture's alpha times the object's, as the exe's.
precision highp float;

#include "bodies/buffer_object.glsl"

layout(location = 0) in vec4 uv; // TEXCOORD0
layout(location = 1) in vec4 depth; // TEXCOORD4
layout(location = 0) out vec4 target;
uniform texture2D Sampler_sMaterialInput0;
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0

void main() {
  float alpha = texture(sampler2D(Sampler_sMaterialInput0, Sampler_sMaterialInput0_S), uv.xy).w;
  target = vec4(fma(-fract(depth.w * 255.0), 0.003921569, fract(depth.w * 1.0)), fract(depth.w * 255.0), 1.0,
                clamp(alpha, 0.0, 1.0) * Object.sObjectAlpha);
}
