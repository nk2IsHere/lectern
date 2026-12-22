#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// The vertex stage of glass in the light of the key light, which a
// build-time mod's look draws beside the cascades. An instance is a cascade.
// It places the vertex in the cascade's square of a map of four, as
// depth/shadow.vert places the opaque casters.
precision highp float;
precision highp int;

// The pass draws no pulled form.
#define PULLED 0

#include "bodies/effect.glsl"
#include "bodies/buffer_object.glsl"
#include "bodies/buffer_instance.glsl"
#include "bodies/standard_block.glsl"

uniform textureBuffer sBufferShadowCascades;

layout(location = 0) in vec4 vsi0_POSITION0;
layout(location = 1) in vec2 vsi1_TEXCOORD0;

layout(location = 0) out vec2 glassUv;
// The colour of the material and its opacity
layout(location = 1) flat out vec4 glassColour;
// The share of the glass in its shadow, then 1 where the material has a base
// texture and 1 where that has an alpha
layout(location = 2) flat out vec3 glassValues;
layout(location = 3) noperspective out float glassDepth;

void main() {
  vec4 p = vsi0_POSITION0;
  vec3 local = p.xyz * Instance.sMeshPositionScale + p.w * Instance.sMeshPositionWScale + Instance.sMeshPositionOffset;
  vec4 at = vec4(local, 1.0);
  vec4 w = vec4(dot(at, Object.sWorldMatrix[0]), dot(at, Object.sWorldMatrix[1]), dot(at, Object.sWorldMatrix[2]), 1.0);
  int cascade = gl_InstanceIndex - gl_BaseInstance;
  float x = dot(w, texelFetch(sBufferShadowCascades, cascade * 13 + 1));
  float y = dot(w, texelFetch(sBufferShadowCascades, cascade * 13 + 2));
  glassDepth = dot(w, texelFetch(sBufferShadowCascades, cascade * 13 + 3));
  gl_ClipDistance[0] = 1.0 + x;
  gl_ClipDistance[1] = 1.0 - x;
  gl_ClipDistance[2] = 1.0 + y;
  gl_ClipDistance[3] = 1.0 - y;
  gl_Position = vec4((x * 0.5 + 0.5 + float(cascade)) * 0.5 - 1.0, y, clamp(glassDepth, 0.0, 1.0), 1.0);

  vec2 uv = vsi1_TEXCOORD0 * Instance.sTexCoordTransform0.zw + Instance.sTexCoordTransform0.xy;
  glassUv = standardUv(STANDARD_FIELD_BASE, uv);
  glassColour = vec4(Standard.baseColor.rgb, Standard.baseColor.w * Object.sObjectAlpha);
  glassValues = vec3(float(bitfieldExtract(Standard.bits.x, 27, 5)) / 31.0,
                     standardHas(STANDARD_BASE) ? 1.0 : 0.0, standardHas(STANDARD_ALPHA_BASE) ? 1.0 : 0.0);
}
